// filter_preview_service.dart — renders the Filters panel's visual
// preset previews: for the selected clip, ONE frame with each
// preset's chain applied to a small copy, so the user picks a look
// by SEEING it on their own footage (the library wave's answer to
// the owner's "the panels look dead" verdict — CapCut shows stock
// photos; we show the user's own frame, graded).
//
// It builds on the R1 ThumbnailService: the base frame is that
// service's first frame of the clip's trim window (already 240px
// wide, already cached). Each graded copy is one tiny ffmpeg run
// through the EXISTING FfmpegRunner — the same argument list runs
// on the system ffmpeg (desktop) and ffmpeg-kit (Android) — and is
// cached next to the thumbnails, per clip + preset. A preview is a
// decoration, never a requirement: every failure answers null and
// the panel simply shows the preset's name tile instead. Nothing
// in here ever throws.

import 'dart:io';

import '../models/clip.dart';
import '../models/video_filter.dart';
import 'ffmpeg_runner.dart';
import 'thumbnail_service.dart';

// What every filter-preview renderer must be able to do.
abstract class FilterPreviewService {
  // Returns a small picture of [clip]'s first frame with [preset]
  // applied, or null when no preview could be made (the panel then
  // shows a name tile). For the "None" preset the answer is the
  // plain frame itself. Implementations never throw.
  Future<File?> previewFor(Clip clip, VideoFilterPreset preset);

  // Returns a small picture of [clip]'s first frame with an
  // arbitrary filter [chain] applied — the LUT tile's route: a
  // LUT's chain (lut3d reading the imported file) is composed by
  // the filter model, not by a preset, so the tile asks for the
  // chain directly. [cacheKey] names the chain's cache slot (one
  // per imported LUT file), keeping its previews distinct from
  // every preset's. Null when no preview could be made (the tile
  // then shows the LUT's name only). Implementations never throw.
  Future<File?> previewForChain(Clip clip, String chain, String cacheKey);
}

// Picks the platform's preview service, mirroring
// createDefaultThumbnailService: an FfmpegFilterPreviewService over
// the platform's own runner, reusing the given thumbnail service
// for its base frames.
FilterPreviewService createDefaultFilterPreviewService(
  ThumbnailService thumbnails,
) {
  return FfmpegFilterPreviewService(
    runner: createDefaultRunner(),
    thumbnails: thumbnails,
  );
}

// Renders previews by running each preset's chain over the clip's
// first thumbnail frame, caching the results on disk so a preset is
// only ever rendered once per clip + trim window.
class FfmpegFilterPreviewService implements FilterPreviewService {
  // The executor the render commands run through.
  final FfmpegRunner runner;

  // Where the base frames come from (the R1 thumbnail service).
  final ThumbnailService thumbnails;

  // Where the graded copies live. Null = alongside the base frame
  // (the thumbnail cache folder). Tests pass their own folder.
  final Directory? cacheDirOverride;

  // Not const: the service keeps an in-flight map (below).
  FfmpegFilterPreviewService({
    required this.runner,
    required this.thumbnails,
    this.cacheDirOverride,
  });

  // Renders currently running, keyed by their output file path.
  // A panel rebuild mid-render (seventeen tiles asking at once,
  // then asking again) shares ONE run per preview instead of
  // starting duplicates.
  final Map<String, Future<File?>> _inFlight = {};

  @override
  Future<File?> previewFor(Clip clip, VideoFilterPreset preset) async {
    try {
      // "None" grades nothing: its preview is the plain frame
      // itself, which only the frame lookup below can answer.
      if (preset.chain.isEmpty) {
        final frames = await thumbnails.thumbnailsFor(clip);
        return frames.isEmpty ? null : frames.first;
      }
      // Every real preset renders through the shared chain path,
      // cached under the preset's own name.
      return await _preview(clip, preset.chain, preset.name);
    } catch (_) {
      // Previews are decoration: ANY failure means a name tile.
      return null;
    }
  }

  @override
  Future<File?> previewForChain(
    Clip clip,
    String chain,
    String cacheKey,
  ) async {
    try {
      // The work itself (below); any failure at all answers null.
      return await _preview(clip, chain, cacheKey);
    } catch (_) {
      // Previews are decoration: ANY failure means a name tile.
      return null;
    }
  }

  // Finds or renders the preview for [clip] + [chain]: the base
  // frame from the thumbnail service, the cache file beside it
  // (named from the frame plus [cacheKey]), and — on a cache
  // miss — one shared render run.
  Future<File?> _preview(Clip clip, String chain, String cacheKey) async {
    // The base frame: the thumbnail service's first frame of the
    // trim window. No frame, no preview.
    final frames = await thumbnails.thumbnailsFor(clip);
    if (frames.isEmpty) return null;
    final frame = frames.first;

    // This preview's cache file: next to the frame (or in the
    // override folder), named from the frame's own cache name
    // (which already encodes clip + trim window) plus the chain's
    // key. The key is pinned to file-name-safe characters: a LUT's
    // key comes from its file name, which may hold anything.
    final safeKey = cacheKey.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final dir = cacheDirOverride ?? frame.parent;
    final frameName = frame.uri.pathSegments.last;
    final baseName = frameName.contains('.')
        ? frameName.substring(0, frameName.lastIndexOf('.'))
        : frameName;
    final out = File('${dir.path}/preview_${baseName}_$safeKey.jpg');

    // Cache hit: a previous run already rendered this preview.
    if (await out.exists() && await out.length() > 0) return out;

    // Share a render already running for this exact preview.
    final running = _inFlight[out.path];
    if (running != null) return running;
    // Start the render and remember it until it settles.
    final future = _render(frame, chain, out);
    _inFlight[out.path] = future;
    // Forget the run once it finishes — the file on disk is the
    // lasting cache, not this map.
    future.whenComplete(() => _inFlight.remove(out.path));
    return future;
  }

  // The render itself: one ffmpeg run applying [chain] to the
  // base frame — the SAME chain string the export composes (for a
  // LUT, the model's lut3d chain), so the tile shows the look the
  // export will produce. Answers the output file on success, null
  // on any failure.
  Future<File?> _render(
    File frame,
    String chain,
    File out,
  ) async {
    try {
      // Make sure the cache folder exists before ffmpeg writes.
      await out.parent.create(recursive: true);
      // One frame in, the chain, one frame out. The frame is
      // already 240px wide (the thumbnail service's doing), so no
      // scaling is needed here.
      final result = await runner.run(
        [
          '-y',
          '-i', frame.path,
          '-vf', chain,
          '-frames:v', '1',
          '-q:v', '4',
          out.path,
        ],
        outputPath: out.path,
      );
      // Only a successful run that actually wrote a file counts.
      if (result.success && await out.exists() && await out.length() > 0) {
        return out;
      }
      return null;
    } catch (_) {
      // A failed render is a name tile, never an error.
      return null;
    }
  }
}
