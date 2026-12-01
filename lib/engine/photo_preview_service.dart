// photo_preview_service.dart — renders the photo editor's live
// preview: the photo with its turns, canvas crop and colour look
// applied, downscaled to screen size.
//
// The render is ONE ffmpeg run through the EXISTING FfmpegRunner,
// built by the PhotoCommandBuilder's preview variant — the same
// base chain the export uses, so the preview is the truth, only
// smaller. Results are cached on disk (in the same cache folder
// the thumbnails use, so Settings' Clear cache covers them too),
// keyed by everything that changes the picture: the source file
// (path + size + modification time), the canvas, the turns, the
// flip, the straighten angle, the background fill, the whole
// filter look, the fix, the deep-colour shelf, the double
// exposure, and the Edits list's shut eyes (wave 47 — an eye
// changes the picture without changing any value). The title
// and sticker are NOT
// in this render — the photo screen draws those itself, from the
// same PNGs the export overlays, at the same placements.
//
// A preview is a decoration with a fallback (the plain photo), so
// every failure answers null and nothing in here ever throws —
// the same contract as the thumbnail and filter-preview services.

import 'dart:convert';
import 'dart:io';

import '../models/photo_edit.dart';
import 'ffmpeg_runner.dart';
import 'photo_command_builder.dart';
import 'thumbnail_service.dart';

// What every photo-preview renderer must be able to do.
abstract class PhotoPreviewService {
  // Returns the graded, downscaled preview picture for [edit], or
  // null when no preview could be made (the screen then shows the
  // plain photo). Implementations never throw.
  Future<File?> previewFor(PhotoEdit edit);
}

// Picks the platform's preview service, mirroring
// createDefaultThumbnailService: an FfmpegPhotoPreviewService
// over the platform's own runner.
PhotoPreviewService createDefaultPhotoPreviewService() {
  return FfmpegPhotoPreviewService(runner: createDefaultRunner());
}

// Renders previews by running the builder's preview command,
// caching the results on disk so a look is only ever rendered
// once per photo + settings.
class FfmpegPhotoPreviewService implements PhotoPreviewService {
  // The executor the render commands run through.
  final FfmpegRunner runner;

  // The command builder (the preview variant of the export).
  final PhotoCommandBuilder builder;

  // Where the preview cache lives. Null = the thumbnail cache
  // folder. Tests pass their own folder.
  final Directory? cacheDirOverride;

  // Not const: the service keeps an in-flight map (below).
  FfmpegPhotoPreviewService({
    required this.runner,
    this.builder = const PhotoCommandBuilder(),
    this.cacheDirOverride,
  });

  // Renders currently running, keyed by their output file path —
  // a screen asking again mid-render (a slider settling, a panel
  // opening) shares ONE run per preview.
  final Map<String, Future<File?>> _inFlight = {};

  @override
  Future<File?> previewFor(PhotoEdit edit) async {
    try {
      // The work itself (below); any failure at all answers null.
      return await _preview(edit);
    } catch (_) {
      // Previews are decoration: ANY failure means the plain
      // photo stays on screen.
      return null;
    }
  }

  // Finds or renders the preview for [edit]: the cache file from
  // the edit's key, a cache hit when it exists, otherwise one
  // shared render run.
  Future<File?> _preview(PhotoEdit edit) async {
    // The source must exist to be rendered at all.
    final source = File(edit.sourcePath);
    if (!await source.exists()) return null;
    // The source's stamp: a re-saved photo at the same path is a
    // different picture and must not inherit the old preview.
    final stat = await source.stat();

    // This preview's cache file, in the shared cache folder.
    final dir = cacheDirOverride ??
        FfmpegThumbnailService.defaultCacheDir();
    final key = _cacheKey(edit, stat);
    final out = File('${dir.path}/photo_$key.jpg');

    // Cache hit: a previous run already rendered this preview.
    if (await out.exists() && await out.length() > 0) return out;

    // Share a render already running for this exact preview.
    final running = _inFlight[out.path];
    if (running != null) return running;
    // Start the render and remember it until it settles.
    final future = _render(edit, out);
    _inFlight[out.path] = future;
    // Forget the run once it finishes — the file on disk is the
    // lasting cache, not this map.
    future.whenComplete(() => _inFlight.remove(out.path));
    return future;
  }

  // The render itself: one ffmpeg run of the builder's preview
  // command. Answers the output file on success, null on any
  // failure.
  Future<File?> _render(PhotoEdit edit, File out) async {
    try {
      // Make sure the cache folder exists before ffmpeg writes.
      await out.parent.create(recursive: true);
      // The preview command for this edit.
      final args = builder.buildPreview(edit: edit, outputPath: out.path);
      final result = await runner.run(args, outputPath: out.path);
      // Only a successful run that actually wrote a file counts.
      if (result.success && await out.exists() && await out.length() > 0) {
        return out;
      }
      return null;
    } catch (_) {
      // A failed render is the plain photo, never an error.
      return null;
    }
  }

  // The stable cache key for one photo + look: an FNV-1a hash of
  // the source path, the source's size and modification stamp,
  // and every setting that changes the base picture (canvas,
  // turns, flip, the straighten angle, the background fill, the
  // whole filter look, the fix, the deep-colour shelf and the
  // double exposure, as JSON) — PLUS the Edits list's shut eyes
  // (wave 47): an eye changes the rendered picture without
  // changing any stored value above, so the eyes themselves
  // ride in the key, or a rested step would keep serving the
  // preview rendered while it was awake. Title and sticker
  // are excluded on purpose — they are
  // not in the render. (The hash is the same hand-rolled FNV-1a
  // the thumbnail service uses; String.hashCode is not stable
  // across restarts and this cache must be.)
  static String _cacheKey(PhotoEdit edit, FileStat stat) {
    // The shut eyes, sorted by name: the same set always
    // spells the same key text.
    final eyes = edit.disabledSteps.map((s) => s.name).toList()..sort();
    // The text being hashed: everything that changes the picture.
    final text = '${edit.sourcePath}|${stat.size}|'
        '${stat.modified.microsecondsSinceEpoch}|'
        '${edit.canvas.name}|${edit.quarterTurns}|${edit.flipH}|'
        '${edit.straighten}|'
        '${jsonEncode(edit.background.toJson())}|'
        '${jsonEncode(edit.filter.toJson())}|'
        '${jsonEncode(edit.fix.toJson())}|'
        '${jsonEncode(edit.colour.toJson())}|'
        '${jsonEncode(edit.doubleExposure.toJson())}|'
        '${eyes.join(',')}';
    // FNV-1a 32-bit: xor each code unit in, then multiply by the
    // FNV prime, keeping to 32 bits.
    var hash = 0x811c9dc5;
    for (final unit in text.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    // Eight hex digits — short and filename-safe.
    return hash.toRadixString(16).padLeft(8, '0');
  }
}
