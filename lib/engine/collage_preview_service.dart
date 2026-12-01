// collage_preview_service.dart — renders the collage screen's
// live preview: the collage itself, downscaled to screen size.
//
// The render is ONE ffmpeg run through the EXISTING FfmpegRunner,
// built by the CollageCommandBuilder's preview variant — the
// same graph the export uses, so the preview is the truth, only
// smaller. Results are cached on disk (in the same cache folder
// the thumbnails and photo previews use, so Settings' Clear
// cache covers them too), keyed by everything that changes the
// picture: every source photo (path + size + modification time),
// the layout, the gap and the gap colour.
//
// A preview is a decoration with a fallback (a plain "making
// preview" space), so every failure answers null and nothing in
// here ever throws — the same contract as the photo preview and
// thumbnail services.

import 'dart:io';

import '../models/collage.dart';
import 'collage_command_builder.dart';
import 'ffmpeg_runner.dart';
import 'thumbnail_service.dart';

// What every collage-preview renderer must be able to do.
abstract class CollagePreviewService {
  // Returns the downscaled preview picture for [settings], or
  // null when no preview could be made (the screen then shows
  // its placeholder). Implementations never throw.
  Future<File?> previewFor(CollageSettings settings);
}

// Picks the platform's preview service, mirroring
// createDefaultPhotoPreviewService: an FfmpegCollagePreviewService
// over the platform's own runner.
CollagePreviewService createDefaultCollagePreviewService() {
  return FfmpegCollagePreviewService(runner: createDefaultRunner());
}

// Renders previews by running the builder's preview command,
// caching the results on disk so a collage is only ever rendered
// once per photos + settings.
class FfmpegCollagePreviewService implements CollagePreviewService {
  // The executor the render commands run through.
  final FfmpegRunner runner;

  // The command builder (the preview variant of the export).
  final CollageCommandBuilder builder;

  // Where the preview cache lives. Null = the thumbnail cache
  // folder. Tests pass their own folder.
  final Directory? cacheDirOverride;

  // Not const: the service keeps an in-flight map (below).
  FfmpegCollagePreviewService({
    required this.runner,
    this.builder = const CollageCommandBuilder(),
    this.cacheDirOverride,
  });

  // Renders currently running, keyed by their output file path —
  // a screen asking again mid-render (a slider settling, a
  // layout tap) shares ONE run per preview.
  final Map<String, Future<File?>> _inFlight = {};

  @override
  Future<File?> previewFor(CollageSettings settings) async {
    try {
      // The work itself (below); any failure at all answers null.
      return await _preview(settings);
    } catch (_) {
      // Previews are decoration: ANY failure means the
      // placeholder stays on screen.
      return null;
    }
  }

  // Finds or renders the preview for [settings]: the cache file
  // from the settings' key, a cache hit when it exists,
  // otherwise one shared render run.
  Future<File?> _preview(CollageSettings settings) async {
    // Every source must exist to be rendered at all.
    final stats = <FileStat>[];
    for (final path in settings.photoPaths) {
      // This photo's file.
      final source = File(path);
      if (!await source.exists()) return null;
      // Its stamp: a re-saved photo at the same path is a
      // different picture and must not inherit the old preview.
      stats.add(await source.stat());
    }

    // This preview's cache file, in the shared cache folder.
    final dir = cacheDirOverride ??
        FfmpegThumbnailService.defaultCacheDir();
    final key = _cacheKey(settings, stats);
    final out = File('${dir.path}/collage_$key.jpg');

    // Cache hit: a previous run already rendered this preview.
    if (await out.exists() && await out.length() > 0) return out;

    // Share a render already running for this exact preview.
    final running = _inFlight[out.path];
    if (running != null) return running;
    // Start the render and remember it until it settles.
    final future = _render(settings, out);
    _inFlight[out.path] = future;
    // Forget the run once it finishes — the file on disk is the
    // lasting cache, not this map.
    future.whenComplete(() => _inFlight.remove(out.path));
    return future;
  }

  // The render itself: one ffmpeg run of the builder's preview
  // command. Answers the output file on success, null on any
  // failure.
  Future<File?> _render(CollageSettings settings, File out) async {
    try {
      // Make sure the cache folder exists before ffmpeg writes.
      await out.parent.create(recursive: true);
      // The preview command for these settings.
      final args = builder.buildPreview(settings: settings, outputPath: out.path);
      final result = await runner.run(args, outputPath: out.path);
      // Only a successful run that actually wrote a file counts.
      if (result.success && await out.exists() && await out.length() > 0) {
        return out;
      }
      return null;
    } catch (_) {
      // A failed render is the placeholder, never an error.
      return null;
    }
  }

  // The stable cache key for one collage: an FNV-1a hash of
  // every photo's path, size and modification stamp, plus the
  // layout, the gap and the gap colour — everything that
  // changes the picture. (The hash is the same hand-rolled
  // FNV-1a the photo preview uses; String.hashCode is not
  // stable across restarts and this cache must be.)
  static String _cacheKey(CollageSettings settings, List<FileStat> stats) {
    // The text being hashed: everything that changes the
    // picture, the photos in cell order.
    final buffer = StringBuffer();
    for (var i = 0; i < settings.photoPaths.length; i++) {
      buffer.write('${settings.photoPaths[i]}|${stats[i].size}|'
          '${stats[i].modified.microsecondsSinceEpoch}|');
    }
    buffer.write('${settings.layout.name}|${settings.gap}|'
        '${settings.background.name}');
    // FNV-1a 32-bit: xor each code unit in, then multiply by
    // the FNV prime, keeping to 32 bits.
    var hash = 0x811c9dc5;
    for (final unit in buffer.toString().codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    // Eight hex digits — short and filename-safe.
    return hash.toRadixString(16).padLeft(8, '0');
  }
}
