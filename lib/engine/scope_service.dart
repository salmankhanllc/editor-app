// scope_service.dart — renders the Filters panel's pro colour
// scopes (wave 22): a Histogram, a Waveform and a Vectorscope
// computed from the selected clip's preview frame AFTER the
// project's grade has been applied to it, so the scopes measure
// the picture the export will actually produce — the scopes the
// pro editors (Premiere's Lumetri Scopes, DaVinci's) put beside
// the grading tools, brought here as pure measurement.
//
// A scope is ANALYSIS ONLY: nothing in here touches the project,
// the filter model or the export — the service reads one cached
// thumbnail frame, runs it through the grade chain the panel
// hands it, then through ffmpeg's own scope filter, and answers
// a PNG. Every failure answers null and the panel simply shows
// the scope's name instead. Nothing in here ever throws.
//
// The three scope filters were verified present in ffmpeg 8.1.2
// before being written here (`ffmpeg -h filter=histogram`,
// `-h filter=waveform`, `-h filter=vectorscope`), and each chain
// below was rendered through the real binary on a test frame:
//   * histogram parade — the three colour channels side by side
//     (the default "stack" form is a tall 256x636 strip; parade
//     is the readable one, 768 wide for any frame);
//   * waveform column — brightness down each picture column, the
//     standard monitor form (output: frame width x 256);
//   * vectorscope color — the colour wheel with the hues painted
//     in their own colours (output 256x256).

import 'dart:io';

import '../models/clip.dart';
import 'ffmpeg_runner.dart';
import 'thumbnail_service.dart';

// The three scopes the panel offers. [chain] is the ffmpeg filter
// that draws the scope from one graded frame.
enum ScopeKind {
  // How the tones are spread, per colour channel.
  histogram('Histogram', 'histogram=display_mode=parade'),

  // Brightness across the picture, column by column.
  waveform('Waveform', 'waveform=mode=column'),

  // Where the colours sit on the colour wheel.
  vectorscope('Vectorscope', 'vectorscope=mode=color');

  // Enums with fields need a const constructor.
  const ScopeKind(this.label, this.chain);

  // The name shown on the panel's scope switch and image.
  final String label;

  // The ffmpeg scope filter for this view (verified above).
  final String chain;
}

// What every scope renderer must be able to do.
abstract class ScopeService {
  // Returns a PNG of [kind]'s scope for [clip]'s preview frame,
  // graded by [gradeChain] first when one is given (the project's
  // active fix + look chains, composed by the panel exactly as
  // the export composes them — null = the plain frame). Returns
  // null when no scope could be made (the panel then shows the
  // scope's name only). Implementations never throw.
  Future<File?> scopeFor(Clip clip, ScopeKind kind, {String? gradeChain});
}

// Picks the platform's scope service, mirroring
// createDefaultFilterPreviewService: an FfmpegScopeService over
// the platform's own runner, reusing the given thumbnail service
// for its base frames.
ScopeService createDefaultScopeService(ThumbnailService thumbnails) {
  return FfmpegScopeService(
    runner: createDefaultRunner(),
    thumbnails: thumbnails,
  );
}

// Renders scopes by running the scope filter over the clip's
// first thumbnail frame — graded first, when a grade chain is
// given — caching the PNGs on disk so a scope is only ever
// rendered once per clip + trim window + grade + kind.
class FfmpegScopeService implements ScopeService {
  // The executor the render commands run through.
  final FfmpegRunner runner;

  // Where the base frames come from (the R1 thumbnail service).
  final ThumbnailService thumbnails;

  // Where the scope PNGs live. Null = alongside the base frame
  // (the thumbnail cache folder). Tests pass their own folder.
  final Directory? cacheDirOverride;

  // Not const: the service keeps an in-flight map (below).
  FfmpegScopeService({
    required this.runner,
    required this.thumbnails,
    this.cacheDirOverride,
  });

  // Renders currently running, keyed by their output file path.
  // A panel asking again mid-render (a rebuild, a grade change
  // landing back on a cached scope) shares ONE run per scope
  // instead of starting duplicates.
  final Map<String, Future<File?>> _inFlight = {};

  @override
  Future<File?> scopeFor(
    Clip clip,
    ScopeKind kind, {
    String? gradeChain,
  }) async {
    try {
      // The work itself (below); any failure at all answers null.
      return await _scope(clip, kind, gradeChain);
    } catch (_) {
      // Scopes are measurement decoration: ANY failure means the
      // panel shows the scope's name, never an error.
      return null;
    }
  }

  // Finds or renders the scope for [clip] + [kind] + [gradeChain]:
  // the base frame from the thumbnail service, the cache file
  // beside it (named from the frame, the kind, and a hash of the
  // grade chain — so a changed grade re-renders the scope and a
  // repeated grade is a cache hit), and — on a cache miss — one
  // shared render run.
  Future<File?> _scope(
    Clip clip,
    ScopeKind kind,
    String? gradeChain,
  ) async {
    // The base frame: the thumbnail service's first frame of the
    // trim window — the same frame the preset tiles grade. No
    // frame, no scope.
    final frames = await thumbnails.thumbnailsFor(clip);
    if (frames.isEmpty) return null;
    final frame = frames.first;

    // This scope's cache file: next to the frame (or in the
    // override folder), named from the frame's own cache name
    // (which already encodes clip + trim window), the scope kind,
    // and the grade chain's hash (or "plain" with no grade).
    final dir = cacheDirOverride ?? frame.parent;
    final frameName = frame.uri.pathSegments.last;
    final baseName = frameName.contains('.')
        ? frameName.substring(0, frameName.lastIndexOf('.'))
        : frameName;
    final gradeTag =
        gradeChain == null ? 'plain' : _fnv1a(gradeChain);
    final out =
        File('${dir.path}/scope_${baseName}_${kind.name}_$gradeTag.png');

    // Cache hit: a previous run already rendered this scope.
    if (await out.exists() && await out.length() > 0) return out;

    // Share a render already running for this exact scope.
    final running = _inFlight[out.path];
    if (running != null) return running;
    // Start the render and remember it until it settles.
    final future = _render(frame, kind, gradeChain, out);
    _inFlight[out.path] = future;
    // Forget the run once it finishes — the file on disk is the
    // lasting cache, not this map.
    future.whenComplete(() => _inFlight.remove(out.path));
    return future;
  }

  // The render itself: one ffmpeg run — the base frame, the grade
  // chain first when one is given (so the scope analyses the
  // GRADED picture), then the scope filter — one PNG out. Answers
  // the output file on success, null on any failure.
  Future<File?> _render(
    File frame,
    ScopeKind kind,
    String? gradeChain,
    File out,
  ) async {
    try {
      // Make sure the cache folder exists before ffmpeg writes.
      await out.parent.create(recursive: true);
      // The chain: the grade (when the project has one) ahead of
      // the scope filter, comma-joined like every chain in here.
      final chain =
          gradeChain == null ? kind.chain : '$gradeChain,${kind.chain}';
      // One frame in, the chain, one PNG out. PNG (not JPEG): a
      // scope is a measurement drawing — its thin lines and flat
      // colours must not smear the way JPEG would smear them.
      final result = await runner.run(
        [
          '-y',
          '-i', frame.path,
          '-vf', chain,
          '-frames:v', '1',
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
      // A failed render is a name-only scope, never an error.
      return null;
    }
  }

  // A stable short hash of one grade chain, for cache file names:
  // FNV-1a 32-bit over the chain text (the thumbnail service's
  // own recipe — String.hashCode is only stable within one run,
  // and the cache must survive restarts).
  static String _fnv1a(String text) {
    // FNV-1a: xor each code unit in, then multiply by the prime.
    var hash = 0x811c9dc5;
    for (final unit in text.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    // Eight hex digits — short and filename-safe.
    return hash.toRadixString(16).padLeft(8, '0');
  }
}
