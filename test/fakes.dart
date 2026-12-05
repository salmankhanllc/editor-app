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
// FakeMomentFinder hands the Audio panel's Loud moments
// section a canned per-second loudness series (and records
// what it was asked to listen to), so the find → list → trim
// flow runs without a real file ever being listened to.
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
//
// FakeClipperSource (wave 63) answers the Clipper door's
// fetch with canned video facts (or a canned failure) and
// "downloads" by writing a real dummy file into a temp
// folder — real for the same library reason as the photo-
// to-video fake. Its downloads can be made to hang (so a
// test can watch the progress state and press Cancel), to
// fail with a canned error, or to finish at once.
//
// FakeSfxService (wave 70) "renders" a built-in sound effect
// by writing dummy bytes under the effect's own file name and
// copies for a project for real, so the library sheet's
// browse → preview → add flow runs without synthesising a
// sound. FakeMySoundsStore keeps the My Sounds shelf in
// memory, and FakeSfxPreviewPlayer only records the sheet's
// play/stop asks on a notifier — no test ever makes a sound.
//
// FakePrompterCamera (wave 72) stands in for the phone's
// camera behind the Teleprompter's seam: its preview is a
// stand-in panel, its stopRecording answers a canned path
// (no file is written — the flows that consume it probe
// through FakeMediaProbe), and open() can be planted to
// fail with the seam's named reason, so the record flow's
// every outcome runs without a phone.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'package:editor/account/key_value_store.dart';
import 'package:editor/clipper/clipper_source.dart';
import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/collage_preview_service.dart';
import 'package:editor/engine/cutout_service.dart';
import 'package:editor/engine/person_segmenter.dart';
import 'package:editor/models/cutout_settings.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/filter_preview_service.dart';
import 'package:editor/engine/frame_save_service.dart';
import 'package:editor/engine/layout_service.dart';
import 'package:editor/models/facecam_box.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/moment_finder.dart';
import 'package:editor/engine/photo_preview_service.dart';
import 'package:editor/engine/scope_service.dart';
import 'package:editor/engine/noise_floor.dart';
import 'package:editor/engine/noise_residual.dart';
import 'package:editor/engine/photo_video_builder.dart';
import 'package:editor/engine/photo_video_service.dart';
import 'package:editor/engine/post_image_renderer.dart';
import 'package:editor/engine/prompter_camera.dart';
import 'package:editor/engine/sfx_catalogue.dart';
import 'package:editor/engine/sfx_preview.dart';
import 'package:editor/engine/animated_sticker_service.dart';
import 'package:editor/engine/scene_service.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/direct_clip_session.dart';
import 'package:editor/engine/face_finder.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/models/scene_settings.dart';
import 'package:editor/engine/sfx_service.dart';
import 'package:editor/engine/silence_finder.dart';
import 'package:editor/engine/sound_analyser.dart';
import 'package:editor/engine/thumbnail_service.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/models/collage.dart';
import 'package:editor/models/photo_edit.dart';
import 'package:editor/models/placed_sticker.dart';
import 'package:editor/models/post_pack.dart';
import 'package:editor/storage/logo_store.dart';
import 'package:editor/storage/my_sounds_store.dart';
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

// A PostImageRenderer that never draws (wave 74): it
// records every card ask and answers the stand-in file it
// was given — a real file on disk, so the sheet's preview
// paints it the way it would paint a render — so a widget
// test can drive the Post Generator's choose → edit →
// save flow without a real draw. Pass [error] to make the
// ask fail with that error instead (the sheet's failure
// path).
class FakePostImageRenderer implements PostImageRenderer {
  FakePostImageRenderer(this.standIn, {this.error});

  // The file every successful ask answers with.
  final File standIn;

  // When set, renderCard() throws this instead of answering.
  final Object? error;

  // Every (frameFile, template, platform, title) this
  // renderer was asked to draw, in order.
  final List<
      ({
        File? frameFile,
        PostTemplate template,
        PostPlatform platform,
        String title
      })> asks = [];

  @override
  Future<File> renderCard({
    required File? frameFile,
    required PostTemplate template,
    required PostPlatform platform,
    required String title,
  }) async {
    // Remember the ask for the test's assertions.
    asks.add((
      frameFile: frameFile,
      template: template,
      platform: platform,
      title: title,
    ));
    // The canned failure, when the test asked for one.
    final failure = error;
    if (failure != null) throw failure;
    // The stand-in, as a finished render would answer.
    return standIn;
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

// A CaptionRecognizer that never listens to anything
// (wave 68): it answers the same canned segments for every
// window and records each ask, so a widget test can prove
// the Auto captions sheet asked about the right window in
// the right language and then stored the grouped cues.
// Pass [error] to make the ask fail with that error instead
// (the sheet's failure path), and [waitForCancel] to make
// the ask hang until cancel() is called — it then throws
// the 'cancelled' exception, the way the real listener
// answers a cancel (the sheet's cancel path). [progress]
// is reported through the ask's onProgress before it
// answers, in order.
class FakeCaptionRecognizer implements CaptionRecognizer {
  FakeCaptionRecognizer({
    this.segments = const [],
    this.error,
    this.progress = const [],
    this.waitForCancel = false,
  });

  // The segments handed back for any window.
  final List<RecognizedSegment> segments;

  // When set, recognize() throws this instead of answering.
  final Object? error;

  // The progress fractions reported before answering.
  final List<double> progress;

  // When true, recognize() waits until cancel() is called
  // and then throws the 'cancelled' exception.
  final bool waitForCancel;

  // Every (path, windowStart, windowLength, language) this
  // recogniser was asked about, in order.
  final List<(String, Duration, Duration, CaptionLanguage)> asks = [];

  // How many times cancel() was called.
  int cancelCalls = 0;

  // The completer a waitForCancel ask hangs on; cancel()
  // completes it with the 'cancelled' exception.
  Completer<List<RecognizedSegment>>? _pending;

  @override
  Future<List<RecognizedSegment>> recognize({
    required String sourcePath,
    required Duration windowStart,
    required Duration windowLength,
    required CaptionLanguage language,
    void Function(double progress)? onProgress,
  }) async {
    // Remember the ask for the test's assertions.
    asks.add((sourcePath, windowStart, windowLength, language));
    // Report the canned progress, in order.
    for (final fraction in progress) {
      onProgress?.call(fraction);
    }
    // The hanging ask: completes only through cancel().
    if (waitForCancel) {
      // The completer this ask waits on.
      final pending = Completer<List<RecognizedSegment>>();
      _pending = pending;
      return pending.future;
    }
    // The canned failure, when the test asked for one.
    final failure = error;
    if (failure != null) throw failure;
    return segments;
  }

  @override
  void cancel() {
    // Remember the call for the test's assertions.
    cancelCalls++;
    // A hanging ask answers as cancelled (the real
    // listener's own answer to a cancel).
    final pending = _pending;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(
        const CaptionRecognitionException(
          'cancelled',
          'Listening was cancelled — your captions were not changed.',
        ),
      );
    }
    _pending = null;
  }
}

// A MomentFinder that never listens to anything: it answers
// the same canned per-second loudness series for every window
// and records each ask, so a widget test can prove the panel
// asked about the right window and then drive the find →
// list → trim flow (the panel runs the REAL peak picker over
// the canned series, so the moments a test sees are the
// picker's own). Pass [error] to make the ask fail with that
// error instead (the panel's failure path).
class FakeMomentFinder implements MomentFinder {
  FakeMomentFinder({this.series = const [], this.error});

  // The per-second loudness series handed back for any window.
  final List<double> series;

  // When set, measure() throws this instead of answering.
  final Object? error;

  // Every (path, start, duration) this finder was asked about,
  // in order.
  final List<(String, Duration, Duration)> asks = [];

  @override
  Future<List<double>> measure(
    String path, {
    required Duration start,
    required Duration duration,
  }) async {
    // Remember the ask for the test's assertions.
    asks.add((path, start, duration));
    // The canned failure, when the test asked for one.
    final failure = error;
    if (failure != null) throw failure;
    return series;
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

// A ClipLayoutService that never bakes anything real
// (wave 67): it writes a small dummy file into [dir] and
// answers the canned tall facts — or, when [failure] is set,
// throws it as a LayoutException, the way the real service
// refuses. Every ask is recorded for assertions.
class FakeClipLayoutService implements ClipLayoutService {
  FakeClipLayoutService(this.dir, {this.failure});

  // The folder the dummy bakes are written into.
  final Directory dir;

  // When set, every bake throws a LayoutException with this
  // message instead of baking (a named refusal, e.g. the
  // already-tall words).
  final String? failure;

  // Every (sourcePath, box) this service was asked to bake,
  // in order.
  final List<(String, FacecamBox)> asks = [];

  @override
  Future<LayoutResult> bake({
    required String sourcePath,
    required int sourceWidth,
    required int sourceHeight,
    required Duration sourceDuration,
    required FacecamBox box,
  }) async {
    // Remember the ask for the test's assertions.
    asks.add((sourcePath, box));
    // The planted refusal, when one is set.
    if (failure != null) throw LayoutException(failure!);
    // The dummy bake: a real file with a few bytes.
    final file = File(
        '${dir.path}/layout_fake_${asks.length}.mp4');
    await file.writeAsBytes(const [1, 2, 3]);
    // The canned facts: the tall frame, the asked length.
    return LayoutResult(
      filePath: file.path,
      width: 1080,
      height: 1920,
      duration: sourceDuration,
      hasAudio: true,
    );
  }
}

// A PersonSegmenter that never reads anything real (wave
// 73): it writes a small dummy mask file at the asked path
// and answers the person share the test scripted — the
// [fractions] list is consumed one per ask (the last one
// repeats), or [failure] is thrown for the ask indexes in
// [failAt]. Every ask is recorded for assertions.
class FakePersonSegmenter implements PersonSegmenter {
  FakePersonSegmenter({
    this.fractions = const [0.4],
    this.failAt = const {},
    this.failureCode = 'segmenterFailed',
    this.failureMessage = 'The person reader failed.',
  });

  // The person shares answered, one per ask (the last
  // repeats when the asks run past the list).
  final List<double> fractions;

  // Ask indexes (0-based) that throw instead of answering.
  final Set<int> failAt;

  // The thrown failure's code and words.
  final String failureCode;
  final String failureMessage;

  // Every (imagePath, maskPath) this segmenter was asked
  // to read, in order.
  final List<(String, String)> asks = [];

  @override
  Future<SegmentMaskInfo> segment({
    required String imagePath,
    required String maskPath,
  }) async {
    // This ask's index, for the script and the record.
    final index = asks.length;
    // Remember the ask for the test's assertions.
    asks.add((imagePath, maskPath));
    // A scripted failure throws, like a real refusal.
    if (failAt.contains(index)) {
      throw SegmenterException(failureCode, failureMessage);
    }
    // The dummy mask: a real file with a few bytes, where
    // the composite would read it.
    await File(maskPath).writeAsBytes(const [7, 7, 7]);
    // The scripted share for this ask (the last repeats).
    final fraction =
        fractions[index < fractions.length ? index : fractions.length - 1];
    return SegmentMaskInfo(width: 720, height: 404, personFraction: fraction);
  }
}

// A PersonCutoutService that never bakes anything real
// (wave 73): it writes a small dummy file into [dir] and
// answers the canned facts and frame counts — or, when
// [failure] is set, throws it (a CutoutException or a
// CutoutCancelled). Every ask is recorded, and
// cancelCurrentRun calls are counted.
class FakePersonCutoutService implements PersonCutoutService {
  FakePersonCutoutService(this.dir, {this.failure, this.cancelSelf = false});

  // The folder the dummy bakes are written into.
  final Directory dir;

  // When set, every bake throws this object instead of
  // baking (a named refusal, or a CutoutCancelled).
  final Object? failure;

  // When true, every bake cancels its own token and then
  // throws CutoutCancelled — the shape a bake takes when
  // the user presses the sheet's Cancel mid-bake, so the
  // flow's cancelled path can be exercised end to end.
  final bool cancelSelf;

  // Every video ask, in order: the source path and the
  // settings it was baked with.
  final List<(String, CutoutSettings)> videoAsks = [];

  // Every still ask, in order: the photo path and the
  // settings it was baked with.
  final List<(String, CutoutSettings)> stillAsks = [];

  // How many times a running stage was told to stop.
  int cancelRunCalls = 0;

  @override
  Future<CutoutResult> cutoutVideo({
    required String sourcePath,
    required int sourceWidth,
    required int sourceHeight,
    required Duration trimStart,
    required Duration trimEnd,
    required CutoutSettings settings,
    required CutoutCancelToken token,
    required CutoutProgress onProgress,
  }) async {
    // Remember the ask for the test's assertions.
    videoAsks.add((sourcePath, settings));
    // The self-cancel, when armed (see the field).
    if (cancelSelf) {
      token.cancel();
      throw const CutoutCancelled();
    }
    // The planted failure, when one is set.
    if (failure != null) throw failure!;
    // Progress completes, like a real bake's does.
    onProgress(1, 'Done');
    // The dummy bake: a real file with a few bytes.
    final file = File('${dir.path}/cutout_fake_${videoAsks.length}.mp4');
    await file.writeAsBytes(const [1, 2, 3]);
    // The canned facts: the source's own shape and window,
    // and counts in which every frame held the person.
    return CutoutResult(
      filePath: file.path,
      width: sourceWidth,
      height: sourceHeight,
      duration: trimEnd - trimStart,
      hasAudio: true,
      framesTotal: 20,
      framesWithPerson: 20,
      framesKeptOriginal: 0,
      framesFailed: 0,
    );
  }

  @override
  Future<CutoutStillResult> cutoutStill({
    required String photoPath,
    required int photoWidth,
    required int photoHeight,
    required CutoutSettings settings,
    required CutoutCancelToken token,
    required CutoutProgress onProgress,
  }) async {
    // Remember the ask for the test's assertions.
    stillAsks.add((photoPath, settings));
    // The planted failure, when one is set.
    if (failure != null) throw failure!;
    // Progress completes, like a real bake's does.
    onProgress(1, 'Done');
    // The dummy bake: a real file with a few bytes.
    final file = File('${dir.path}/cutout_still_fake_${stillAsks.length}.png');
    await file.writeAsBytes(const [1, 2, 3]);
    // The canned facts: the photo's own size.
    return CutoutStillResult(
      filePath: file.path,
      width: photoWidth,
      height: photoHeight,
    );
  }

  @override
  void cancelCurrentRun() {
    // Counted, so a test can prove the sheet's Cancel
    // reached the service.
    cancelRunCalls++;
  }
}

// A DirectClipService that never analyses or renders
// anything real (wave 80): its analyse answers the
// canned [analysis] (or throws [analysisFailure]), its
// frame grab writes a small dummy file, and its render
// writes a small dummy file into [dir] and answers the
// canned facts — except moments whose start stands in
// [failStarts], which throw a named DirectClipException
// (so a batch's failure-doesn't-kill-the-batch flow can
// be exercised). [hangAnalyse] / [hangRender] park the
// call until the matching cancel lands, then throw
// DirectClipCancelled — the shape the sheet's Cancel
// paths are tested against. Every ask is recorded.
class FakeDirectClipService implements DirectClipService {
  FakeDirectClipService(
    this.dir, {
    this.analysis,
    List<DirectClipAnalysis>? analyses,
    this.analysisFailure,
    this.failStarts = const {},
    this.hangAnalyse = false,
    this.hangAnalyseCalls = const {},
    this.hangRender = false,
    this.hangRenderCalls = const {},
    this.faceCheckFailedStarts = const {},
  }) : _analysisQueue = List.of(analyses ?? const []);

  // The folder the dummy grabs and renders are written into.
  final Directory dir;

  // The analysis handed back for any video (null = an
  // empty, speechless analysis).
  final DirectClipAnalysis? analysis;

  // Analyses handed back IN ORDER, one per analyse()
  // call, ahead of [analysis] (wave 81: a sheet test
  // that re-runs Find needs the second answer to differ
  // from the first).
  final List<DirectClipAnalysis> _analysisQueue;

  // The 1-based analyse() call numbers that hang until
  // cancelListening(), like [hangAnalyse] but for one
  // chosen call (wave 81: the re-run that must still be
  // in flight while the test reads the sheet).
  final Set<int> hangAnalyseCalls;

  // When set, analyse() throws this instead of answering.
  final Object? analysisFailure;

  // The starts of the moments whose renders fail with a
  // named reason (see the class note).
  final Set<Duration> failStarts;

  // When true, analyse() waits until cancelListening()
  // is called and then throws DirectClipCancelled.
  final bool hangAnalyse;

  // When true, render() waits until cancelCurrentRun()
  // is called and then throws DirectClipCancelled.
  final bool hangRender;

  // The 1-based render() call numbers that hang until
  // cancelCurrentRun(), like [hangRender] but for one
  // chosen call (wave 82: a batch interrupted AFTER an
  // earlier clip already landed — the phone-crash shape).
  final Set<int> hangRenderCalls;

  // The starts of the moments whose made clips report
  // that their face reading could not run (wave 82: the
  // sheet's one-line face note stands on this flag).
  final Set<Duration> faceCheckFailedStarts;

  // Every analyse ask, in order: the path, the length
  // and the language.
  final List<(String, Duration, CaptionLanguage)> analyseAsks = [];

  // Every frame grab ask, in order: the source path and
  // the moment asked for.
  final List<(String, Duration)> grabAsks = [];

  // Every frame grab's asked long-side cap, in order
  // (null = no cap asked — the sheet's thumbnail grabs;
  // the face reading's grabs ask 480, wave 82).
  final List<int?> grabMaxLongSides = [];

  // Every render ask, in order: the moment and the
  // title it was made with.
  final List<(ClipMoment, String)> renderAsks = [];

  // How many times each cancel brake was pulled.
  int cancelListeningCalls = 0;
  int cancelRunCalls = 0;

  // The completers the hanging calls wait on; the
  // matching cancel completes them with the cancelled
  // exception.
  Completer<DirectClipAnalysis>? _pendingAnalyse;
  Completer<MadeClip>? _pendingRender;

  @override
  Future<DirectClipAnalysis> analyse({
    required String sourcePath,
    required Duration duration,
    required CaptionLanguage language,
    required DirectClipToken token,
    required DirectClipProgress onProgress,
  }) async {
    // Remember the ask for the test's assertions.
    analyseAsks.add((sourcePath, duration, language));
    // The hanging ask: completes only through
    // cancelListening() — every ask when [hangAnalyse]
    // stands, or the numbered asks in [hangAnalyseCalls].
    if (hangAnalyse || hangAnalyseCalls.contains(analyseAsks.length)) {
      final pending = Completer<DirectClipAnalysis>();
      _pendingAnalyse = pending;
      return pending.future;
    }
    // The planted failure, when one is set.
    final failure = analysisFailure;
    if (failure != null) throw failure;
    // Progress completes, like a real analysis's does.
    onProgress(1, 'Done');
    // The queued answer for this call, when the queue
    // still holds one.
    if (_analysisQueue.isNotEmpty) return _analysisQueue.removeAt(0);
    // The canned analysis (or the empty default).
    return analysis ??
        const DirectClipAnalysis(
          moments: [],
          speechFound: false,
          speechNote: null,
        );
  }

  @override
  Future<String> grabFrame({
    required String videoPath,
    required Duration at,
    int? maxLongSide,
  }) async {
    // Remember the ask for the test's assertions.
    grabAsks.add((videoPath, at));
    grabMaxLongSides.add(maxLongSide);
    // The dummy frame: a real file holding a real 1x1
    // PNG's bytes — the sheet DECODES the grabbed frame
    // for its rows, so junk bytes would surface as an
    // image error in the flow tests.
    final file = File('${dir.path}/dc_grab_${grabAsks.length}.jpg');
    await file.writeAsBytes(_onePixelPng);
    return file.path;
  }

  @override
  Future<MadeClip> render({
    required String sourcePath,
    required int sourceWidth,
    required int sourceHeight,
    required Duration sourceDuration,
    required ClipMoment moment,
    required String title,
    required DirectClipToken token,
    required DirectClipProgress onProgress,
  }) async {
    // Remember the ask for the test's assertions.
    renderAsks.add((moment, title));
    // The hanging render: completes only through
    // cancelCurrentRun() — every ask when [hangRender]
    // stands, or the numbered asks in [hangRenderCalls]
    // (wave 82: the second render hanging is how a test
    // stands where the phone died — after clip 1 landed).
    if (hangRender || hangRenderCalls.contains(renderAsks.length)) {
      final pending = Completer<MadeClip>();
      _pendingRender = pending;
      return pending.future;
    }
    // The planted per-moment failure, when this moment
    // is one of them.
    if (failStarts.contains(moment.start)) {
      throw const DirectClipException(
        'This moment could not be made (fake).',
      );
    }
    // The real render's stage words, in its order (wave
    // 82: the sheet's step log is written from these, so
    // the fake speaks the same stages or the log tests
    // would prove nothing).
    onProgress(0.03, 'Looking for a face…');
    onProgress(0.48, 'Drawing the title and captions…');
    onProgress(0.58, 'Making the clip…');
    onProgress(1, 'Done');
    // The dummy render: a real file with a few bytes.
    final file = File('${dir.path}/dc_fake_${renderAsks.length}.mp4');
    await file.writeAsBytes(const [1, 2, 3]);
    // The canned facts: the tall frame, the moment's
    // own length, sound present, the full-frame framing
    // — and the face-reader flag for the moments the
    // test planted it on.
    return MadeClip(
      filePath: file.path,
      title: title,
      duration: moment.length,
      width: 1080,
      height: 1920,
      hasAudio: true,
      faceLayout: false,
      faceCheckFailed: faceCheckFailedStarts.contains(moment.start),
    );
  }

  @override
  void cancelListening() {
    // Counted, so a test can prove the sheet's Cancel
    // reached the service.
    cancelListeningCalls++;
    // A hanging analyse answers cancelled.
    final pending = _pendingAnalyse;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(const DirectClipCancelled());
    }
  }

  @override
  void cancelCurrentRun() {
    // Counted, so a test can prove the sheet's Cancel
    // reached the service.
    cancelRunCalls++;
    // A hanging render answers cancelled.
    final pending = _pendingRender;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(const DirectClipCancelled());
    }
  }
}

// A DirectClipSessionStore that keeps everything in
// memory (wave 82): the saved session and the step log
// stand on the fake where a test can read them back,
// and a test can SEED either one — a saved session plus
// a dangling log is exactly the state a reopened sheet
// must recover from. Every call is recorded.
class FakeDirectClipSessionStore implements DirectClipSessionStore {
  FakeDirectClipSessionStore({this.session, List<String>? logLines})
      : logLines = List.of(logLines ?? const []);

  // The session load() answers (save() replaces it).
  DirectClipSession? session;

  // The step log's lines, oldest first (startLog()
  // clears them; appendLog() adds one).
  final List<String> logLines;

  // How many times each write was asked for.
  int saveCalls = 0;
  int startLogCalls = 0;

  @override
  Future<DirectClipSession?> load() async => session;

  @override
  Future<void> save(DirectClipSession session) async {
    saveCalls++;
    this.session = session;
  }

  @override
  Future<void> startLog() async {
    startLogCalls++;
    logLines.clear();
  }

  @override
  Future<void> appendLog(String line) async {
    logLines.add(line);
  }

  @override
  Future<List<String>> readLog() async => List.of(logLines);
}

// A FaceFinder that never runs a model (wave 80): it
// answers the canned [face] (or null — no face), or
// throws [error] (a FaceFinderException), and records
// every ask.
class FakeFaceFinder implements FaceFinder {
  FakeFaceFinder({this.face, this.error});

  // The face handed back for any frame (null = none).
  final FaceBox? face;

  // When set, findFace() throws this instead of answering.
  final Object? error;

  // Every frame path this finder was asked about, in order.
  final List<String> asks = [];

  @override
  Future<FaceBox?> findFace({required String imagePath}) async {
    // Remember the ask for the test's assertions.
    asks.add(imagePath);
    // The planted failure, when one is set.
    final failure = error;
    if (failure != null) throw failure;
    return face;
  }
}

// A real 1x1 PNG's bytes: the smallest honest picture,
// for fakes whose file gets decoded by a sheet's stage
// (the scene flow's grabbed frame).
const List<int> _onePixelPng = [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00,
  0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01,
  0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F,
  0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00, 0x05, 0x00,
  0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
];

// A PhotoSceneService that never renders anything real
// (wave 79): its probe answers the scripted person (or
// none), its frame grab writes a small dummy file, and
// its render writes a small dummy file into [dir] and
// answers the canned facts — or, when [failure] is set,
// throws it (a SceneException or a SceneCancelled).
// Every ask is recorded, discarded probe masks are
// recorded, and cancelCurrentRun calls are counted.
class FakePhotoSceneService implements PhotoSceneService {
  FakePhotoSceneService(
    this.dir, {
    this.personFound = true,
    this.probeNote,
    this.failure,
    this.cancelSelf = false,
  });

  // The folder the dummy grabs and renders are written into.
  final Directory dir;

  // The probe's scripted answer: whether a person stands.
  final bool personFound;

  // The probe's scripted note (the reader's words when it
  // could not answer), or null for the plain answers.
  final String? probeNote;

  // When set, every render throws this object instead of
  // rendering (a named refusal, or a SceneCancelled).
  final Object? failure;

  // When true, every render cancels its own token and then
  // throws SceneCancelled — the shape a bake takes when
  // the user presses the sheet's Cancel mid-bake.
  final bool cancelSelf;

  // Every probe ask, in order: the image path probed.
  final List<String> probeAsks = [];

  // Every frame grab ask, in order: the source path and
  // the moment asked for.
  final List<(String, Duration)> grabAsks = [];

  // Every render ask, in order: the photo path, the
  // settings it was baked with, and whether a person
  // layer was handed in (a mask path stood).
  final List<(String, SceneSettings, bool)> renderAsks = [];

  // Every probe mask the sheet discarded (a null entry =
  // a discard with no mask — a not-found probe).
  final List<String?> discardedMasks = [];

  // How many times a running stage was told to stop.
  int cancelRunCalls = 0;

  @override
  Future<ScenePersonProbe> probePerson({
    required String imagePath,
    required int imageWidth,
    required int imageHeight,
  }) async {
    // Remember the ask for the test's assertions.
    probeAsks.add(imagePath);
    // The scripted answer: a person (with a dummy mask
    // path — the flow tests only check it was handed on),
    // or nobody, carrying the scripted note when one was
    // set.
    return ScenePersonProbe(
      found: personFound,
      personFraction: personFound ? 0.4 : 0,
      maskPath: personFound ? '${dir.path}/probe_mask.png' : null,
      note: personFound ? null : probeNote,
    );
  }

  @override
  Future<void> discardProbe(String? maskPath) async {
    // Recorded, so a test can prove the sheet threw an
    // unconsumed mask away.
    discardedMasks.add(maskPath);
  }

  @override
  Future<String> grabFrame({
    required String videoPath,
    required Duration at,
  }) async {
    // Remember the ask for the test's assertions.
    grabAsks.add((videoPath, at));
    // The dummy frame: a real file holding a real 1x1
    // PNG's bytes — the sheet's stage DECODES the grabbed
    // frame, so junk bytes would surface as an image
    // error in the flow tests.
    final file = File('${dir.path}/grab_fake_${grabAsks.length}.jpg');
    await file.writeAsBytes(_onePixelPng);
    return file.path;
  }

  @override
  Future<SceneResult> renderScene({
    required String photoPath,
    required int photoWidth,
    required int photoHeight,
    required int canvasWidth,
    required int canvasHeight,
    required Duration duration,
    required SceneSettings settings,
    required String? maskPath,
    required SceneCancelToken token,
    required SceneProgress onProgress,
  }) async {
    // Remember the ask for the test's assertions.
    renderAsks.add((photoPath, settings, maskPath != null));
    // The self-cancel, when armed (see the field).
    if (cancelSelf) {
      token.cancel();
      throw const SceneCancelled();
    }
    // The planted failure, when one is set.
    if (failure != null) throw failure!;
    // Progress completes, like a real bake's does.
    onProgress(1, 'Done');
    // The dummy render: a real file with a few bytes.
    final file = File('${dir.path}/scene_fake_${renderAsks.length}.mp4');
    await file.writeAsBytes(const [1, 2, 3]);
    // The canned facts: the asked canvas and length, the
    // silent track a scene always carries, and layered
    // exactly when a mask was handed in.
    return SceneResult(
      filePath: file.path,
      width: canvasWidth,
      height: canvasHeight,
      duration: duration,
      hasAudio: true,
      layered: maskPath != null,
    );
  }

  @override
  void cancelCurrentRun() {
    // Counted, so a test can prove the sheet's Cancel
    // reached the service.
    cancelRunCalls++;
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

// The canned Clipper facts a FakeClipperSource fetch answers
// with (unless the test plants its own): a 12:34 stream
// whose one quality is a single-file 1280×720 MP4 of about
// 10 MB (wave 66's option shape over wave 63's facts). The
// thumbnail URL is deliberately unroutable (example.invalid)
// so widget tests exercise the card's picture fallback and
// no test ever touches the network.
ClipperVideoInfo fakeClipperInfo(String videoId) {
  return ClipperVideoInfo(
    videoId: videoId,
    title: 'Fake Stream Title',
    author: 'Fake Channel',
    duration: const Duration(minutes: 12, seconds: 34),
    thumbnailUrl: 'https://example.invalid/thumb.jpg',
    options: const [
      // The one quality: a muxed (single-file) 720p MP4.
      ClipperQualityOption(
        width: 1280,
        height: 720,
        container: 'mp4',
        sizeBytes: 10 * 1024 * 1024,
        videoPart: ClipperStreamCandidate(
          kind: ClipperStreamKind.muxed,
          width: 1280,
          height: 720,
          sizeBytes: 10 * 1024 * 1024,
          container: 'mp4',
          videoCodec: 'avc1.64001f',
          audioCodec: 'mp4a.40.2',
        ),
      ),
    ],
  );
}

// The wave-66 canned facts: a fetch offering THREE
// qualities — a 1080p MP4 PAIR (a 190 MB picture part and
// a 10 MB sound part, 200 MB in all), a 720p single-file
// MP4 of 45 MB, and a 360p single-file WebM of 12 MB — so
// the picker's rows, the default (the tallest), the
// retargeting and the pair's merge phase can all be
// exercised without the network.
ClipperVideoInfo fakeClipperQualityInfo(String videoId) {
  return ClipperVideoInfo(
    videoId: videoId,
    title: 'Fake Stream Title',
    author: 'Fake Channel',
    duration: const Duration(minutes: 12, seconds: 34),
    thumbnailUrl: 'https://example.invalid/thumb.jpg',
    options: const [
      // 1080p: an MP4 pair (picture-only AVC + AAC sound).
      ClipperQualityOption(
        width: 1920,
        height: 1080,
        container: 'mp4',
        sizeBytes: 200 * 1024 * 1024,
        videoPart: ClipperStreamCandidate(
          kind: ClipperStreamKind.videoOnly,
          width: 1920,
          height: 1080,
          sizeBytes: 190 * 1024 * 1024,
          container: 'mp4',
          videoCodec: 'avc1.640028',
          bitrateBps: 2500000,
        ),
        audioPart: ClipperStreamCandidate(
          kind: ClipperStreamKind.audioOnly,
          width: 0,
          height: 0,
          sizeBytes: 10 * 1024 * 1024,
          container: 'mp4',
          audioCodec: 'mp4a.40.2',
          bitrateBps: 128000,
          isDefaultAudio: true,
        ),
      ),
      // 720p: a single-file MP4.
      ClipperQualityOption(
        width: 1280,
        height: 720,
        container: 'mp4',
        sizeBytes: 45 * 1024 * 1024,
        videoPart: ClipperStreamCandidate(
          kind: ClipperStreamKind.muxed,
          width: 1280,
          height: 720,
          sizeBytes: 45 * 1024 * 1024,
          container: 'mp4',
          videoCodec: 'avc1.64001f',
          audioCodec: 'mp4a.40.2',
        ),
      ),
      // 360p: a single-file WebM.
      ClipperQualityOption(
        width: 640,
        height: 360,
        container: 'webm',
        sizeBytes: 12 * 1024 * 1024,
        videoPart: ClipperStreamCandidate(
          kind: ClipperStreamKind.muxed,
          width: 640,
          height: 360,
          sizeBytes: 12 * 1024 * 1024,
          container: 'webm',
          videoCodec: 'vp09.00.31.08',
          audioCodec: 'opus',
        ),
      ),
    ],
  );
}

// A ClipperSource that never touches the network (wave 63):
// fetchInfo answers the canned facts (or throws the planted
// failure), and startDownload hands back a
// FakeClipperDownload that writes a real dummy file into
// [dir] — real, because the project library drops clips
// whose files are gone (the photo-to-video fake's lesson).
// Wave 66: the download takes the picked quality option,
// and a pair option runs the pair's course — part files
// written, the merging stage, parts removed — so the
// screen's pair flow is exercised end to end.
class FakeClipperSource implements ClipperSource {
  FakeClipperSource(this.dir);

  // The folder the dummy downloads are written into.
  final Directory dir;

  // The facts the next fetch answers with (the canned ones
  // when null). A test may plant its own to vary the card.
  ClipperVideoInfo? info;

  // When set, fetchInfo throws this instead of answering.
  ClipperException? fetchError;

  // When set, every download fails with this.
  ClipperException? downloadError;

  // When set, a pair download's merge fails with this
  // (wave 66): the parts are removed and no file lands.
  ClipperException? mergeError;

  // When true, downloads neither finish nor fail on their
  // own: they end only through cancel() (or the test calling
  // the download's succeed()). For the progress/cancel tests.
  bool downloadsHang = false;

  // When true, a pair download writes its picture part and
  // a PARTIAL sound part, reports 60%, then hangs: only
  // cancel() ends it (wave 66, for the cleanup test).
  bool hangDuringAudioPart = false;

  // When true, a pair download lands both parts and stands
  // in its merging stage until the test calls the
  // download's succeed() (or cancel()) (wave 66).
  bool hangDuringMerge = false;

  // Every video id this source was asked to fetch, in order.
  final List<String> fetchedIds = [];

  // Every download this source started, in order.
  final List<FakeClipperDownload> downloads = [];

  @override
  Future<ClipperVideoInfo> fetchInfo(String videoId) async {
    // Remember the ask for the test's assertions.
    fetchedIds.add(videoId);
    // A planted failure wins over the canned facts.
    final error = fetchError;
    if (error != null) throw error;
    return info ?? fakeClipperInfo(videoId);
  }

  @override
  ClipperDownload startDownload(
    ClipperVideoInfo info,
    ClipperQualityOption option,
  ) {
    // The download task, remembered for the test (with the
    // option it was started for, so a test can prove the
    // picker retargeted the download).
    final download = FakeClipperDownload(this, info, option);
    downloads.add(download);
    return download;
  }
}

// One FakeClipperSource download (see ClipperDownload for
// the contract). A single-file option reports a halfway
// fraction, then either finishes by writing its dummy file,
// fails with the source's planted error, or — when the
// source's downloadsHang stands — waits for cancel() /
// succeed(). A pair option (wave 66) writes its two part
// files with combined fractions, turns to its merging
// stage, removes the parts and lands the joined dummy
// file — with the source's hangDuringAudioPart /
// hangDuringMerge / mergeError steering the course.
class FakeClipperDownload implements ClipperDownload {
  FakeClipperDownload(this._source, this._info, this.option) {
    // Start on the next microtask, so the screen's awaits
    // are attached before anything can land.
    scheduleMicrotask(_start);
  }

  // The source whose planted outcomes steer this download.
  final FakeClipperSource _source;

  // The fetched video being "downloaded".
  final ClipperVideoInfo _info;

  // The quality option this download was started for (the
  // test reads it to prove the picker retargeted).
  final ClipperQualityOption option;

  // Progress events, closed when the download ends.
  final StreamController<double?> _progress = StreamController<double?>();

  // Stage events, closed when the download ends.
  final StreamController<ClipperDownloadStage> _stage =
      StreamController<ClipperDownloadStage>();

  // The stage the download currently stands in.
  ClipperDownloadStage currentStage = ClipperDownloadStage.downloading;

  // The part files this download wrote, in order (a pair
  // only): kept after they are removed, so a test can
  // prove the cleanup by their absence from the disk.
  final List<String> writtenPartPaths = [];

  // The result the screen awaits.
  final Completer<File> _result = Completer<File>();

  // True once cancel() was called (the test can assert the
  // screen's Cancel really reached the download).
  bool cancelled = false;

  // True once the download has ended in any way.
  bool ended = false;

  @override
  Stream<double?> get progress => _progress.stream;

  @override
  Stream<ClipperDownloadStage> get stage => _stage.stream;

  @override
  Future<File> get result => _result.future;

  // The automatic course: a planted failure first; then a
  // pair takes the pair's course and a single file the
  // single course (see the class note).
  Future<void> _start() async {
    if (ended) return;
    // Every download starts in its downloading stage.
    _setStage(ClipperDownloadStage.downloading);
    // A planted failure ends the download with it.
    final error = _source.downloadError;
    if (error != null) {
      ended = true;
      await _closeStreams();
      _result.completeError(error);
      return;
    }
    if (option.isPair) {
      await _startPair();
      return;
    }
    // The single-file course: a halfway fraction, then a
    // hang if asked, or success.
    _progress.add(0.5);
    if (_source.downloadsHang) return;
    await succeed();
  }

  // The pair's course (wave 66): the picture part lands
  // (30% of the combined whole), the sound part lands
  // (80%), the stage turns to merging, and the merge
  // finishes the download — unless a planted hang or the
  // merge failure steers it elsewhere.
  Future<void> _startPair() async {
    // The picture part lands: a real dummy part file.
    await _writePart('video', 'mp4', const [1, 2, 3]);
    _progress.add(0.3);
    if (_source.hangDuringAudioPart) {
      // A PARTIAL sound part, the combined 60%, then the
      // hang: only cancel() ends this download now.
      await _writePart('audio', 'm4a', const [1]);
      _progress.add(0.6);
      return;
    }
    // The sound part lands whole.
    await _writePart('audio', 'm4a', const [4, 5, 6]);
    _progress.add(0.8);
    // Both parts in: the merging stage.
    _setStage(ClipperDownloadStage.merging);
    // A planted merge failure: the parts are removed, no
    // file lands, and the failure is the outcome.
    final mergeError = _source.mergeError;
    if (mergeError != null) {
      ended = true;
      await _deleteParts();
      await _closeStreams();
      _result.completeError(mergeError);
      return;
    }
    // A planted merge hang: succeed() (or cancel()) ends it.
    if (_source.hangDuringMerge) return;
    await _finishMerge();
  }

  // Stands the download in [stage], on the field and the
  // stream alike.
  void _setStage(ClipperDownloadStage stage) {
    currentStage = stage;
    if (!_stage.isClosed) _stage.add(stage);
  }

  // Writes one dummy part file and remembers its path for
  // the cleanup (and the tests' absence checks).
  Future<void> _writePart(String kind, String ext, List<int> bytes) async {
    // The part's path, named from the video id.
    final path = '${_source.dir.path}/${_info.videoId}_fake.$kind.$ext';
    await File(path).writeAsBytes(bytes);
    writtenPartPaths.add(path);
  }

  // Removes every part file this download wrote (the real
  // source's habit: a merge — done, failed or cancelled —
  // leaves no parts behind).
  Future<void> _deleteParts() async {
    for (final path in writtenPartPaths) {
      // The part file, removed when it stands.
      final file = File(path);
      if (await file.exists()) await file.delete();
    }
  }

  // The merge's success: the parts go away and the joined
  // dummy file lands as the result.
  Future<void> _finishMerge() async {
    if (ended) return;
    ended = true;
    await _deleteParts();
    _progress.add(1.0);
    await _closeStreams();
    // The joined file: a few bytes standing in for it,
    // under the option's own finished extension.
    final file = File(
        '${_source.dir.path}/${_info.videoId}_fake.${option.fileExtension}');
    await file.writeAsBytes(const [1, 2, 3]);
    _result.complete(file);
  }

  // Closes the progress and stage streams.
  Future<void> _closeStreams() async {
    await _progress.close();
    await _stage.close();
  }

  // Finishes the download the successful way: for a pair
  // standing in its merge, the merge finishes (parts
  // removed, joined file landed); otherwise the dummy
  // file is written directly, named from the video id the
  // way the real source names it.
  Future<void> succeed() async {
    if (ended) return;
    // A pair in its merge finishes AS a merge.
    if (option.isPair && currentStage == ClipperDownloadStage.merging) {
      await _finishMerge();
      return;
    }
    ended = true;
    _progress.add(1.0);
    await _closeStreams();
    // The dummy file: a few bytes standing in for the video,
    // under the option's own finished extension.
    final file = File(
        '${_source.dir.path}/${_info.videoId}_fake.${option.fileExtension}');
    await file.writeAsBytes(const [1, 2, 3]);
    _result.complete(file);
  }

  @override
  Future<void> cancel() async {
    // Already ended: nothing to do (the real one's habit).
    if (ended) return;
    cancelled = true;
    ended = true;
    // A cancelled pair leaves no parts behind.
    await _deleteParts();
    await _closeStreams();
    _result.completeError(
      const ClipperException(
        ClipperErrorKind.cancelled,
        'Download cancelled.',
      ),
    );
  }
}

// A SfxService that never renders anything real (wave 70):
// ensureRendered "renders" by writing dummy bytes into [dir]
// under the effect's own file name — a REAL file, so the
// sheet's flows (and any later read of the path) behave the
// way they would with a true render — and copyForProject
// copies for real into a placed subfolder, so a test can
// prove the placement owns a different file than the
// library's. Every ask is recorded; [failure], when set, is
// thrown as an SfxException from either method.
class FakeSfxService implements SfxService {
  FakeSfxService(this.dir, {this.failure});

  // The folder the dummy renders and placed copies land in.
  final Directory dir;

  // When set, every call throws an SfxException with this
  // message instead of working (a named failure).
  final String? failure;

  // Every effect this service was asked to render, in order.
  final List<SfxEffect> renderAsks = [];

  // Every source path this service was asked to copy for a
  // project, in order.
  final List<String> copyAsks = [];

  @override
  Future<String> ensureRendered(SfxEffect effect) async {
    // Remember the ask for the test's assertions.
    renderAsks.add(effect);
    // The planted failure, when one is set.
    if (failure != null) throw SfxException(failure!);
    // The dummy render: a real file with a few bytes, under
    // the effect's own name, like the real service's cache.
    // Written synchronously on purpose: widget tests run in a
    // fake-async zone where real file IO never lands between
    // pumps, so an awaited write would hang the sheet's flows.
    final file = File('${dir.path}/${effect.id}.wav');
    file.writeAsBytesSync(const [1, 2, 3]);
    return file.path;
  }

  @override
  Future<String> copyForProject(String sourcePath) async {
    // Remember the ask for the test's assertions.
    copyAsks.add(sourcePath);
    // The planted failure, when one is set.
    if (failure != null) throw SfxException(failure!);
    // The placed copy: the source's bytes under a placed
    // name in a placed subfolder — a different file from the
    // library's, like the real service's copies. Synchronous
    // for the fake-async reason given in ensureRendered.
    final placedDir = Directory('${dir.path}/placed');
    placedDir.createSync(recursive: true);
    final copy = File(
        '${placedDir.path}/placed_fake_${copyAsks.length}_'
        '${sourcePath.split('/').last}');
    File(sourcePath).copySync(copy.path);
    return copy.path;
  }
}

// An AnimatedStickerService that never renders (wave 78):
// ensureRendered records the spec it was asked for and
// writes a small dummy file under the spec's cache name
// (the real service's cache shape), and copyForProject
// copies it into a placed subfolder under a placed name —
// so the sticker studio's compose → place flow runs in a
// widget test with no drawing and no encode. A planted
// [failure] makes every call throw an
// AnimatedStickerException with that message instead, so
// the sheet's real-reason line can be exercised.
class FakeAnimatedStickerService implements AnimatedStickerService {
  FakeAnimatedStickerService(this.dir, {this.failure});

  // The folder the dummy renders and placed copies land in.
  final Directory dir;

  // When set, every call throws an AnimatedStickerException
  // with this message instead of working (a named failure).
  final String? failure;

  // Every spec this service was asked to render, in order.
  final List<AnimatedStickerSpec> renderAsks = [];

  // Every source path this service was asked to copy for a
  // project, in order.
  final List<String> copyAsks = [];

  @override
  Future<String> ensureRendered(AnimatedStickerSpec spec) async {
    // Remember the ask for the test's assertions.
    renderAsks.add(spec);
    // The planted failure, when one is set.
    if (failure != null) throw AnimatedStickerException(failure!);
    // The dummy render: a real file with a few bytes, under
    // the spec's cache name, like the real service's cache.
    // Written synchronously on purpose: widget tests run in
    // a fake-async zone where real file IO never lands
    // between pumps, so an awaited write would hang the
    // sheet's flows (the FakeSfxService rule).
    final folder = Directory(dir.path)..createSync(recursive: true);
    final file = File('${folder.path}/${spec.cacheKey}.apng');
    file.writeAsBytesSync(const [1, 2, 3]);
    return file.path;
  }

  @override
  Future<String> copyForProject(String sourcePath) async {
    // Remember the ask for the test's assertions.
    copyAsks.add(sourcePath);
    // The planted failure, when one is set.
    if (failure != null) throw AnimatedStickerException(failure!);
    // The placed copy: the source's bytes under a placed
    // name in a placed subfolder — a different file from the
    // library's, like the real service's copies. Synchronous
    // for the fake-async reason given in ensureRendered.
    final placedDir = Directory('${dir.path}/placed');
    placedDir.createSync(recursive: true);
    final copy = File(
        '${placedDir.path}/placed_fake_${copyAsks.length}_'
        '${sourcePath.split('/').last}');
    File(sourcePath).copySync(copy.path);
    return copy.path;
  }
}

// A MySoundsStore kept in memory (wave 70): the shelf is a
// plain list the test seeds and inspects; add() answers a
// stored path under [dir] and writes a real dummy file
// there (the real shelf's copies are real files, and the
// sheet's add flow copies FROM the stored path), and
// remove() drops the entry. Every call is recorded.
class FakeMySoundsStore implements MySoundsStore {
  FakeMySoundsStore(this.dir, {List<MySoundEntry>? seed})
      : entries = [...?seed];

  // The folder stored paths pretend to live under.
  final Directory dir;

  // The shelf as it stands, newest first.
  final List<MySoundEntry> entries;

  // Every (sourcePath, displayName, duration) add was asked
  // for, in order.
  final List<(String, String, Duration)> addAsks = [];

  // Every stored path remove was asked for, in order.
  final List<String> removeAsks = [];

  @override
  Future<List<MySoundEntry>> load() async => [...entries];

  @override
  Future<List<MySoundEntry>> add(
    String sourcePath,
    String displayName,
    Duration duration,
  ) async {
    // Remember the ask for the test's assertions.
    addAsks.add((sourcePath, displayName, duration));
    // The stored copy: a REAL dummy file under the fake
    // folder (the real shelf's copies are real files, and
    // other fakes copy from these paths), the new entry at
    // the front, like the real shelf. Written synchronously
    // for the fake-async reason given in FakeSfxService.
    final storedPath =
        '${dir.path}/sound_fake_${addAsks.length}_$displayName';
    File(storedPath).writeAsBytesSync(const [4, 5, 6]);
    entries.insert(
      0,
      MySoundEntry(
        path: storedPath,
        name: displayName,
        duration: duration,
      ),
    );
    return [...entries];
  }

  @override
  Future<List<MySoundEntry>> remove(String storedPath) async {
    // Remember the ask for the test's assertions.
    removeAsks.add(storedPath);
    // Drop the entry, like the real shelf.
    entries.removeWhere((entry) => entry.path == storedPath);
    return [...entries];
  }
}

// A SfxPreviewPlayer that only records (wave 70): play()
// announces the path on its notifier, stop() clears it, and
// nothing ever makes a sound. [playError], when set, is
// thrown by play() instead.
class FakeSfxPreviewPlayer implements SfxPreviewPlayer {
  FakeSfxPreviewPlayer({this.playError});

  // When set, play() throws this instead of playing.
  final Object? playError;

  // The playing path's notifier (this fake's public face).
  final ValueNotifier<String?> _playing = ValueNotifier<String?>(null);

  // Every path play() was asked for, in order.
  final List<String> playAsks = [];

  // How many times stop() was called.
  int stopCalls = 0;

  // True once dispose() was called.
  bool disposed = false;

  @override
  ValueListenable<String?> get playingPath => _playing;

  @override
  Future<void> play(String path) async {
    // Remember the ask for the test's assertions.
    playAsks.add(path);
    // The planted failure, when one is set.
    final failure = playError;
    if (failure != null) throw failure;
    _playing.value = path;
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    _playing.value = null;
  }

  @override
  void dispose() {
    disposed = true;
    _playing.value = null;
  }
}

// A Teleprompter camera that never touches a phone
// (wave 72): open() stands it up (or throws the planted
// [openError], so the unavailable flow runs), the preview
// is a stand-in panel in a camera's colours — a dusk
// gradient with the reader's silhouette — and
// stopRecording() answers [recordedPath] without a file
// ever being written. Every call is recorded, so a test
// can prove the screen's flow drove the seam in order.
class FakePrompterCamera implements PrompterCamera {
  FakePrompterCamera({
    this.openError,
    this.recordedPath = '/fake/prompter/recording-1.mp4',
    this.flipStands = true,
  });

  // When set, open() throws this instead of standing up
  // (the seam's named-reason shape).
  final PrompterCameraException? openError;

  // The path stopRecording() answers.
  final String recordedPath;

  // Whether a second camera stands the other way
  // (canFlip's answer).
  final bool flipStands;

  // True once open() has stood the camera up.
  bool opened = false;

  // True while a recording is in flight.
  bool recording = false;

  // True once close() has let the camera go.
  bool closed = false;

  // How many times flip() was called.
  int flipCalls = 0;

  // How many recordings were started, in total.
  int startCalls = 0;

  @override
  Future<void> open() async {
    // The planted failure, when one is set.
    final failure = openError;
    if (failure != null) throw failure;
    opened = true;
  }

  @override
  Widget buildPreview() {
    // The stand-in preview: a dusk-gradient panel with
    // the reader's silhouette standing centre — in a
    // capture it reads as a camera waiting for its
    // reader, and it never pretends to be a real frame.
    return const DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF33506E), Color(0xFF0D1420)],
        ),
      ),
      child: Center(
        child: Icon(
          // Sized to stand inside the preview's own box
          // (the screen scales the box to cover its view;
          // an icon wider than the box would paint outside
          // it and clip to a sliver — the wave-72 capture
          // caught exactly that at size 150).
          Icons.person,
          size: 40,
          color: Color(0x3DFFFFFF),
        ),
      ),
    );
  }

  @override
  double get aspectRatio => 9 / 16;

  @override
  bool get canFlip => flipStands;

  @override
  Future<void> flip() async {
    flipCalls++;
  }

  @override
  Future<void> startRecording() async {
    startCalls++;
    recording = true;
  }

  @override
  Future<String> stopRecording() async {
    recording = false;
    return recordedPath;
  }

  @override
  Future<void> close() async {
    closed = true;
    opened = false;
  }
}
