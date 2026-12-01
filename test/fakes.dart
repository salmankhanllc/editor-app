// fakes.dart — test doubles shared by the test files.
//
// MemoryKeyValueStore is the in-memory KeyValueStore the account
// and defaults stores are tested against: same contract as the
// SharedPreferences-backed production store, but the "storage" is
// a plain map the test can inspect (e.g. to prove no plain password
// is ever written).
//
// FakeThumbnailService hands timeline cards canned frame files (or
// none), so widget tests exercise the filmstrip without ever
// spawning a real ffmpeg extraction.
//
// FakeFilterPreviewService hands the Filters panel's tiles a canned
// graded picture (or none), so widget tests exercise the visual
// library without ever spawning a real render.
//
// FakeScopeService hands the Filters panel's Scopes section a
// canned scope picture (or none) and records every ask — the
// clip, the scope kind and the grade chain it was handed — so
// widget tests exercise the section (and prove the panel passes
// the project's grade chain) without ever spawning a real render.
//
// FakePhotoPreviewService does the same for the photo editor (its
// preview and its Filters tiles), and FakeFfmpegRunner "renders"
// an export by writing dummy bytes where the output was asked for,
// so save flows can be exercised end to end in widget tests.
//
// FakeFrameSaveService does the same for the Filters panel's
// "Save this frame as a photo" button (wave 58): it records the
// ask and writes dummy bytes where the photo was asked for, so
// the render → Gallery flow runs without a real render.
//
// FakeLutStore "imports" a .cube file by recording the ask and
// answering a canned stored path — no file is ever copied, so the
// picker flows' state seams can be exercised without storage.
//
// FakeLogoStore does the same for the My Brand logo importer
// (wave 20): it records the ask and answers a canned stored path,
// so the Brand screen's logo rows run without storage.
//
// FakeSilenceFinder hands the Audio panel's Cut Silences section
// canned silence ranges (and records what it was asked to listen
// to), so the find → confirm → cut flow runs without a real file
// ever being listened to.
//
// FakeNoiseFloorMeasurer hands the Audio panel's Noise Fix
// section a canned noise floor (and records what it was asked to
// listen to), so the measure → store flow runs without a real
// file ever being listened to. FakeNoiseResidualService answers
// the section's "Hear what's removed" button with a canned file
// path (and records the clip it was asked about), so the
// render → share flow runs without a real render.
//
// FakeSoundAnalyser hands the Quality panel's sound check canned
// levels (and records what it was asked to measure), so the
// check → lines flow runs without a real render ever being
// measured.
//
// FakeMediaProbe answers the media prober's facts from a seeded
// map (and throws for seeded paths), so the pick → probe →
// store flows run without ffprobe ever reading a real file.
//
// FakeCollagePreviewService hands the collage screen a canned
// preview picture (or none), so the collage flow runs without a
// real render.
//
// FakePhotoToVideoService "renders" a photo-to-video by writing
// a real (dummy) file into a temp folder and answering canned
// facts about it — real, because the project library drops
// clips whose files are gone, so a made-up path would silently
// empty the created project.

import 'dart:io';

import 'package:editor/account/key_value_store.dart';
import 'package:editor/engine/collage_preview_service.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/filter_preview_service.dart';
import 'package:editor/engine/frame_save_service.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/photo_preview_service.dart';
import 'package:editor/engine/scope_service.dart';
import 'package:editor/engine/noise_floor.dart';
import 'package:editor/engine/noise_residual.dart';
import 'package:editor/engine/photo_video_builder.dart';
import 'package:editor/engine/photo_video_service.dart';
import 'package:editor/engine/silence_finder.dart';
import 'package:editor/engine/sound_analyser.dart';
import 'package:editor/engine/thumbnail_service.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/collage.dart';
import 'package:editor/models/photo_edit.dart';
import 'package:editor/storage/logo_store.dart';
import 'package:editor/storage/my_stickers_store.dart';
import 'package:editor/storage/look_file.dart';
import 'package:editor/storage/photo_edit_file.dart';
import 'package:editor/storage/looks_store.dart';
import 'package:editor/models/project.dart';
import 'package:editor/models/silence_range.dart';
import 'package:editor/models/sound_levels.dart';
import 'package:editor/models/video_filter.dart';
import 'package:editor/storage/lut_store.dart';

// A KeyValueStore whose strings live in a public in-memory map.
class MemoryKeyValueStore implements KeyValueStore {
  // The stored strings, keyed exactly as the stores key them.
  final Map<String, String> data = {};

  @override
  Future<String?> getString(String key) async => data[key];

  @override
  Future<void> setString(String key, String value) async {
    data[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    data.remove(key);
  }
}

// A ThumbnailService that answers with the same canned frame files
// for every clip. The default (no frames) is the extraction-failed
// world: cards keep their plain icon look. Pass real image files to
// see the filmstrip.
class FakeThumbnailService implements ThumbnailService {
  FakeThumbnailService([this.frames = const []]);

  // The frame files handed back for any clip.
  final List<File> frames;

  @override
  Future<List<File>> thumbnailsFor(Clip clip) async => frames;
}

// A FilterPreviewService that answers with the same canned picture
// for every clip + preset. The default (null) is the render-failed
// world: tiles keep their name-only look. Pass a real image file
// to see graded pictures on the tiles. The chain route (the LUT
// tile) records its asks, so a test can prove the tile requested
// the LUT's own chain under its own cache key. The by-preset route
// records its asks too (wave 56), so a test can prove the Filters
// panel's Before/After compare asked for the neutral look (the
// None preset — the service's plain-frame answer) when held.
class FakeFilterPreviewService implements FilterPreviewService {
  FakeFilterPreviewService([this.preview, this.plainPreview]);

  // The picture handed back for any clip + preset.
  final File? preview;

  // The picture handed back for the None preset (the plain
  // frame), when a test needs it told apart from the graded
  // picture (wave 56's compare capture). Null = answer with
  // [preview], like every other preset.
  final File? plainPreview;

  // Every preset the by-preset route was asked for, in order.
  final List<VideoFilterPreset> presetAsks = [];

  // Every (chain, cacheKey) the chain route was asked for, in order.
  final List<(String, String)> chainAsks = [];

  @override
  Future<File?> previewFor(Clip clip, VideoFilterPreset preset) async {
    // Remember the ask for the test's assertions.
    presetAsks.add(preset);
    // The None preset is the plain frame: its own canned
    // picture when the test supplied one.
    if (preset == VideoFilterPreset.none && plainPreview != null) {
      return plainPreview;
    }
    return preview;
  }

  @override
  Future<File?> previewForChain(
    Clip clip,
    String chain,
    String cacheKey,
  ) async {
    // Remember the ask for the test's assertions.
    chainAsks.add((chain, cacheKey));
    return preview;
  }
}

// A ScopeService that answers with the same canned picture for
// every ask. The default (null) is the render-failed world: the
// Scopes section keeps showing the scope's name on its dark box.
// Every ask is recorded (kind + grade chain), so a test can prove
// the section asked for the scope the user picked, graded by the
// project's own chain.
class FakeScopeService implements ScopeService {
  FakeScopeService([this.scope]);

  // The picture handed back for any scope ask.
  final File? scope;

  // Every (kind, gradeChain) the service was asked for, in order.
  final List<(ScopeKind, String?)> asks = [];

  @override
  Future<File?> scopeFor(
    Clip clip,
    ScopeKind kind, {
    String? gradeChain,
  }) async {
    // Remember the ask for the test's assertions.
    asks.add((kind, gradeChain));
    return scope;
  }
}

// A PhotoPreviewService that answers with the same canned picture
// for every photo edit. The default (null) is the render-failed
// world: the photo screen keeps showing the plain photo. Pass a
// real image file to see the graded picture in the preview. Every
// ask is recorded (wave 56), so a test can prove the photo
// screen's Before/After compare asked for the all-rested edit;
// [answerFor], when given, picks the picture per asked edit
// (the compare capture tells the rested picture apart from the
// graded one this way).
class FakePhotoPreviewService implements PhotoPreviewService {
  FakePhotoPreviewService([this.preview, this.answerFor]);

  // The picture handed back for any photo edit.
  final File? preview;

  // An optional per-edit answer, overriding [preview] when set.
  final File? Function(PhotoEdit edit)? answerFor;

  // Every edit this service was asked to preview, in order.
  final List<PhotoEdit> asks = [];

  @override
  Future<File?> previewFor(PhotoEdit edit) async {
    // Remember the ask for the test's assertions.
    asks.add(edit);
    // A per-edit answer wins when the test supplied one.
    final answer = answerFor;
    if (answer != null) return answer(edit);
    return preview;
  }
}

// A FrameSaveService that never renders anything: it records
// every ask and writes dummy bytes where the photo was asked
// for (a real file, like a render would leave), so a widget
// test can drive the Filters panel's save-frame → Gallery
// flow without a real render. Pass [error] to make the ask
// fail with that error instead (the panel's failure path).
class FakeFrameSaveService implements FrameSaveService {
  FakeFrameSaveService({this.error});

  // When set, saveFrame() throws this instead of answering.
  final Object? error;

  // Every (project, clip, outputOffset, outputPath) this
  // service was asked to render, in order.
  final List<
      ({
        Project project,
        Clip clip,
        Duration outputOffset,
        String outputPath
      })> asks = [];

  @override
  Future<File> saveFrame({
    required Project project,
    required Clip clip,
    required Duration outputOffset,
    required String outputPath,
  }) async {
    // Remember the ask for the test's assertions.
    asks.add((
      project: project,
      clip: clip,
      outputOffset: outputOffset,
      outputPath: outputPath,
    ));
    // The canned failure, when the test asked for one.
    final failure = error;
    if (failure != null) throw failure;
    // A finished render leaves a file behind — write dummy
    // bytes where the photo was asked for.
    final file = File(outputPath);
    await file.writeAsBytes(const [1, 2, 3]);
    return file;
  }
}

// A LutStore that never copies anything: it records every import
// ask and answers a canned stored path in the real importer's
// shape (the luts folder, the display name made filename-safe), so
// a test can drive the load-a-LUT state seam and prove the edit
// ends up pointing at the STORED path, never the picker's.
class FakeLutStore implements LutStore {
  // Every (sourcePath, displayName) this store was asked to
  // import, in order.
  final List<(String, String)> imports = [];

  @override
  Future<String> importLut(String sourcePath, String displayName) async {
    // Remember the ask for the test's assertions.
    imports.add((sourcePath, displayName));
    // The canned stored path, in the real importer's shape.
    return '/luts/lut_1_$displayName';
  }
}

// A LogoStore that never copies anything: it records every
// import ask and answers a canned stored path (in the real
// importer's shape), so the My Brand screen's logo flow can be
// exercised without the app's storage.
class FakeLogoStore implements LogoStore {
  // Every (sourcePath, displayName) this store was asked to
  // import, in order.
  final List<(String, String)> imports = [];

  @override
  Future<String> importLogo(String sourcePath, String displayName) async {
    // Remember the ask for the test's assertions.
    imports.add((sourcePath, displayName));
    // The canned stored path, in the real importer's shape.
    return '/brand/logo_1_$displayName';
  }
}

// A MyStickersStore that never copies anything: it keeps the
// shelf in memory (seeded by the test when it wants a shelf
// already standing), records every add and remove ask, and
// answers canned stored paths in the real store's shape (the
// stickers folder, a stamp, the display name), with the real
// cap enforced — so a widget test can drive the Sticker
// panel's add/choose/delete flow without the app's storage.
class FakeMyStickersStore implements MyStickersStore {
  FakeMyStickersStore([List<String> seed = const []])
      : shelf = [...seed];

  // The shelf as it stands (newest first) — the test may read
  // it back to prove what the flow left behind.
  final List<String> shelf;

  // Every (sourcePath, displayName) this store was asked to
  // add, in order.
  final List<(String, String)> imports = [];

  // Every stored path this store was asked to remove, in order.
  final List<String> removals = [];

  // The stamp the next canned stored path carries.
  int _next = 1;

  @override
  Future<List<String>> load() async => List.of(shelf);

  @override
  Future<List<String>> add(String sourcePath, String displayName) async {
    // Remember the ask for the test's assertions.
    imports.add((sourcePath, displayName));
    // The new copy goes in front (newest first), the real cap
    // enforced from the end.
    shelf.insert(0, '/stickers/sticker_${_next++}_$displayName');
    if (shelf.length > AppMyStickersStore.maxStickers) {
      shelf.removeRange(AppMyStickersStore.maxStickers, shelf.length);
    }
    return List.of(shelf);
  }

  @override
  Future<List<String>> remove(String storedPath) async {
    // Remember the ask, drop the entry when it is there.
    removals.add(storedPath);
    shelf.remove(storedPath);
    return List.of(shelf);
  }
}

// A SilenceFinder that never listens to anything: it answers the
// same canned ranges for every window and records each ask, so a
// widget test can prove the panel asked about the right window
// and then drive the confirm-and-cut flow from the list.
class FakeSilenceFinder implements SilenceFinder {
  FakeSilenceFinder([this.ranges = const []]);

  // The ranges handed back for any window.
  final List<SilenceRange> ranges;

  // Every (path, start, duration) this finder was asked about, in
  // order.
  final List<(String, Duration, Duration)> asks = [];

  @override
  Future<List<SilenceRange>> find(
    String path, {
    required Duration start,
    required Duration duration,
  }) async {
    // Remember the ask for the test's assertions.
    asks.add((path, start, duration));
    return ranges;
  }
}

// A NoiseFloorMeasurer that never listens to anything: it
// answers the same canned floor for every window and records
// each ask, so a widget test can prove the panel asked about
// the right window and then stored the answer on the clip's
// fix. Pass [error] to make the ask fail with that error
// instead (the panel's failure path).
class FakeNoiseFloorMeasurer implements NoiseFloorMeasurer {
  FakeNoiseFloorMeasurer({this.floorDb = -48, this.error});

  // The floor handed back for any window.
  final double floorDb;

  // When set, measure() throws this instead of answering.
  final Object? error;

  // Every (path, start, duration) this measurer was asked
  // about, in order.
  final List<(String, Duration, Duration)> asks = [];

  @override
  Future<double> measure(
    String path, {
    required Duration start,
    required Duration duration,
  }) async {
    // Remember the ask for the test's assertions.
    asks.add((path, start, duration));
    // The canned failure, when the test asked for one.
    final failure = error;
    if (failure != null) throw failure;
    return floorDb;
  }
}

// A NoiseResidualService that never renders anything: it
// answers the same canned file path for every clip and records
// each ask, so a widget test can drive the render → share flow
// without a real render. Pass [error] to make the ask fail.
class FakeNoiseResidualService implements NoiseResidualService {
  FakeNoiseResidualService({
    this.path = '/cache/noise_removed_fake.wav',
    this.error,
  });

  // The file path handed back for any clip.
  final String path;

  // When set, renderRemovedNoise() throws this instead.
  final Object? error;

  // Every clip this service was asked about, in order.
  final List<Clip> asks = [];

  @override
  Future<String> renderRemovedNoise(Clip clip) async {
    // Remember the ask for the test's assertions.
    asks.add(clip);
    // The canned failure, when the test asked for one.
    final failure = error;
    if (failure != null) throw failure;
    return path;
  }
}

// A SoundAnalyser that never measures anything: it answers the
// same canned levels for every path and records each ask, so a
// widget test can prove the panel measured the render it made
// and then read the three lines from the answer.
class FakeSoundAnalyser implements SoundAnalyser {
  FakeSoundAnalyser({
    this.levels = const SoundLevels(
      integratedLufs: -15.2,
      truePeakDb: -0.8,
      quietestDb: -48,
    ),
  });

  // The levels analyse() answers with: a video a bit quiet, a
  // touch hot at its peak, with a little background hiss — so the
  // widget test sees three different verdict words.
  final SoundLevels levels;

  // Every path analyse() was asked to measure, in order.
  final List<String> asks = [];

  @override
  Future<SoundLevels> analyse(String audioPath) async {
    // Remember the ask for the test's assertions.
    asks.add(audioPath);
    // The canned answer.
    return levels;
  }
}

// A MediaProbe that never reads a real file: it answers the
// canned facts it was seeded with — per path when the test
// seeds a map, otherwise the one default answer — records
// every ask, and throws for a path seeded in [failures], so a
// widget test can drive the pick → probe → store flows (the
// Add Video import, the music-video pick) through every
// outcome: has sound, no sound, unreadable.
class FakeMediaProbe implements MediaProbe {
  FakeMediaProbe({
    this.facts = const {},
    this.fallback = const MediaInfo(
      duration: Duration(seconds: 6),
      width: 1280,
      height: 720,
      hasAudio: true,
    ),
    this.failures = const {},
  });

  // The facts answered per exact path (a path not in here gets
  // [fallback]).
  final Map<String, MediaInfo> facts;

  // The facts answered for any path not seeded in [facts]: by
  // default a six-second 720p video WITH sound.
  final MediaInfo fallback;

  // Paths probe() throws for, with the error it throws (the
  // real prober's readable-message shape).
  final Map<String, Exception> failures;

  // Every path probe() was asked about, in order.
  final List<String> asks = [];

  @override
  Future<MediaInfo> probe(String path) async {
    // Remember the ask for the test's assertions.
    asks.add(path);
    // A seeded failure throws, like an unreadable real file.
    final failure = failures[path];
    if (failure != null) throw failure;
    // The seeded facts for this path, or the default answer.
    return facts[path] ?? fallback;
  }
}

// An FfmpegRunner that never runs anything: it writes dummy bytes
// to the requested output path and reports success, so a save or
// export flow can run end to end in a widget test. The argument
// lists it was given are recorded for assertions.
class FakeFfmpegRunner implements FfmpegRunner {
  // Every argument list this runner was asked to run, in order.
  final List<List<String>> calls = [];

  @override
  Future<ExportResult> run(
    List<String> arguments, {
    required String outputPath,
    Duration? totalDuration,
    void Function(double progress)? onProgress,
  }) async {
    // Remember the call for the test's assertions.
    calls.add(arguments);
    // A finished render leaves a file behind — write dummy bytes
    // where the output was asked for, like a real render would.
    await File(outputPath).writeAsBytes(const [1, 2, 3]);
    // Progress completes, like a real render's does.
    onProgress?.call(1.0);
    return ExportResult(success: true, outputPath: outputPath);
  }
}

// A CollagePreviewService that answers with the same canned
// picture for every collage. The default (null) is the
// render-failed world: the collage screen keeps its placeholder.
// Every ask is recorded, so a test can prove the screen asked
// again when the collage changed.
class FakeCollagePreviewService implements CollagePreviewService {
  FakeCollagePreviewService([this.preview]);

  // The picture handed back for any collage.
  final File? preview;

  // Every settings value this service was asked about, in order.
  final List<CollageSettings> asks = [];

  @override
  Future<File?> previewFor(CollageSettings settings) async {
    // Remember the ask for the test's assertions.
    asks.add(settings);
    return preview;
  }
}

// A PhotoToVideoService that never renders anything real: it
// writes a small dummy file into [dir] (named from the photo,
// like the real service names its renders) and answers the
// canned facts. The file must be REAL — the project library's
// lenient load drops clips whose files are gone. Every ask is
// recorded for assertions.
class FakePhotoToVideoService implements PhotoToVideoService {
  FakePhotoToVideoService(this.dir);

  // The folder the dummy renders are written into.
  final Directory dir;

  // Every (photoPath, length, movement) this service was asked
  // to render, in order.
  final List<(String, Duration, PhotoVideoMovement)> asks = [];

  @override
  Future<PhotoVideoResult> render({
    required String photoPath,
    required int photoWidth,
    required int photoHeight,
    required Duration length,
    required PhotoVideoMovement movement,
  }) async {
    // Remember the ask for the test's assertions.
    asks.add((photoPath, length, movement));
    // The dummy render: a real file with a few bytes, named
    // from the photo the way the real service names it.
    final file = File(
        '${dir.path}/${photoVideoBaseName(photoPath)}_fake.mp4');
    await file.writeAsBytes(const [1, 2, 3]);
    // The canned facts: the asked length, the portrait canvas
    // at its 1080p size.
    return PhotoVideoResult(
      filePath: file.path,
      canvas: CanvasPreset.portrait916,
      width: 1080,
      height: 1920,
      duration: length,
    );
  }
}

// A LookShareService that never touches the platform: "writing"
// a share file records the look and stores the REAL writer's
// text under a made-up cache path, and "reading" runs the REAL
// parser over a text the test planted under a path (or over a
// real file the test wrote, through plantFile) — so the My Looks
// shelves' share / bring-in flows run end to end over the actual
// look-file format without a cache folder or a share sheet.
class FakeLookShareService implements LookShareService {
  FakeLookShareService({this.cachePath = '/fake-cache'});

  // The folder the fake "writes" into (a path prefix only — no
  // real file is created for a share).
  final String cachePath;

  // Every look this service was asked to write, in order.
  final List<SavedLook> written = [];

  // Path → text the read side answers from: planted by a share
  // (under the share path) or by the test itself.
  final Map<String, String> texts = {};

  // The path the last share "wrote" (null until one happens).
  String? lastWrittenPath;

  @override
  Future<File> writeShareFile(SavedLook look) async {
    // Remember the ask for the test's assertions.
    written.add(look);
    // The share path: the cache prefix plus the look's own file
    // name — the same name the real service writes under.
    final path = '$cachePath/${lookFileName(look.name)}';
    lastWrittenPath = path;
    // The REAL writer's text, so a later read parses exactly
    // what a receiving phone would receive.
    texts[path] = buildLookFileJson(look);
    return File(path);
  }

  @override
  Future<ParsedLookFile?> readLookFile(String path) async {
    // A planted text wins; otherwise a real file the test wrote
    // is read from disk; anything else is unreadable → null.
    final planted = texts[path];
    if (planted != null) return parseLookFile(planted);
    try {
      return parseLookFile(await File(path).readAsString());
    } catch (_) {
      return null;
    }
  }
}

// A PhotoEditShareService that never touches the platform
// (wave 38): "writing" a share file records the ask and stores
// the REAL writer's text under a made-up cache path, and
// "reading" runs the REAL parser over a text the test planted
// under a path (or over a real file the test wrote) — so the
// photo editor's Edit file flows run end to end over the actual
// edit-file format without a cache folder or a share sheet.
// The FakeLookShareService twin, for the whole photo edit.
class FakePhotoEditShareService implements PhotoEditShareService {
  FakePhotoEditShareService({this.cachePath = '/fake-cache'});

  // The folder the fake "writes" into (a path prefix only — no
  // real file is created for a share).
  final String cachePath;

  // Every (name, edit) this service was asked to write, in order.
  final List<(String, PhotoEdit)> written = [];

  // Path → text the read side answers from: planted by a share
  // (under the share path) or by the test itself.
  final Map<String, String> texts = {};

  // The path the last share "wrote" (null until one happens).
  String? lastWrittenPath;

  @override
  Future<File> writeShareFile(String name, PhotoEdit edit) async {
    // Remember the ask for the test's assertions.
    written.add((name, edit));
    // The share path: the cache prefix plus the edit's own file
    // name — the same name the real service writes under.
    final path = '$cachePath/${photoEditFileName(name)}';
    lastWrittenPath = path;
    // The REAL writer's text, so a later read parses exactly
    // what a receiving phone would receive.
    texts[path] = buildPhotoEditFileJson(name, edit);
    return File(path);
  }

  @override
  Future<ParsedPhotoEditFile?> readPhotoEditFile(String path) async {
    // A planted text wins; otherwise a real file the test wrote
    // is read from disk; anything else is unreadable → null.
    final planted = texts[path];
    if (planted != null) return parsePhotoEditFile(planted);
    try {
      return parsePhotoEditFile(await File(path).readAsString());
    } catch (_) {
      return null;
    }
  }
}
