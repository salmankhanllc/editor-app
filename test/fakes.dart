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
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:editor/account/key_value_store.dart';
import 'package:editor/clipper/clipper_source.dart';
import 'package:editor/engine/caption_recognizer.dart';
import 'package:editor/engine/ffmpeg_runner.dart';
import 'package:editor/engine/layout_service.dart';
import 'package:editor/models/facecam_box.dart';
import 'package:editor/engine/media_probe.dart';
import 'package:editor/engine/moment_finder.dart';
import 'package:editor/engine/noise_floor.dart';
import 'package:editor/engine/sfx_catalogue.dart';
import 'package:editor/engine/sfx_preview.dart';
import 'package:editor/engine/direct_clip_service.dart';
import 'package:editor/engine/ai_moments.dart';
import 'package:editor/engine/template_preview.dart';
import 'package:editor/models/captions.dart';
import 'package:editor/models/podcast_template.dart';
import 'package:editor/engine/clip_srt.dart';
import 'package:editor/engine/cover_service.dart';
import 'package:editor/engine/look_matcher.dart';
import 'package:editor/engine/look_service.dart';
import 'package:editor/engine/silence_finder.dart';
import 'package:editor/models/clip_style.dart';
import 'package:editor/storage/brand_store.dart';
import 'package:editor/engine/direct_clip_session.dart';
import 'package:editor/engine/face_finder.dart';
import 'package:editor/models/direct_clip.dart';
import 'package:editor/engine/sfx_service.dart';
import 'package:editor/engine/thumbnail_service.dart';
import 'package:editor/models/clip.dart';
import 'package:editor/storage/logo_store.dart';
import 'package:editor/storage/my_sounds_store.dart';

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

// A SilenceFinder that never listens to anything
// (wave 87): it answers the same canned silent spans
// for every window and records each ask, so a service
// test can drive the Cut the Pauses render — the cut,
// the remap, the fallback — without a real file ever
// being listened to. Pass [error] to make the ask fail
// with that error instead.
class FakeSilenceFinder implements SilenceFinder {
  FakeSilenceFinder({this.spans = const [], this.error});

  // The silent spans handed back for any window
  // (window-local, as the real listener answers).
  final List<SilenceSpan> spans;

  // When set, findSilences() throws this instead of
  // answering.
  final Object? error;

  // Every (path, windowStart, windowLength) this
  // finder was asked about, in order.
  final List<(String, Duration, Duration)> asks = [];

  @override
  Future<List<SilenceSpan>> findSilences({
    required String sourcePath,
    required Duration windowStart,
    required Duration windowLength,
  }) async {
    // Remember the ask for the test's assertions.
    asks.add((sourcePath, windowStart, windowLength));
    // The canned failure, when the test asked for one.
    final failure = error;
    if (failure != null) throw failure;
    return spans;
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
    final file = File('${dir.path}/layout_fake_${asks.length}.mp4');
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
    this.srtStarts = const {},
    this.unfollowedStarts = const {},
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

  // Every render ask's brand kit, in order (wave 84):
  // the kit the sheet handed in, or null when it handed
  // none (no kit, or the "Use my brand" switch off).
  final List<BrandKit?> renderBrands = [];

  // Every render ask's style, in order (wave 85): the
  // built-in style the sheet's picker stood on, or
  // null while My Brand (or no style) stood.
  final List<ClipStyle?> renderStyles = [];

  // Every render ask's source title and channel, in
  // order (wave 86): the facts a style's title card is
  // drawn from, as the sheet handed them in.
  final List<(String?, String?)> renderSourceFacts = [];

  // Every render ask's Cut the Pauses standing, in
  // order (wave 87): true when the sheet's toggle
  // stood on for that render.
  final List<bool> renderTightens = [];

  // Every render ask's Fact card standing and view
  // count, in order (wave 88): the toggle as the
  // sheet handed it in, and the count the home knew
  // (null when it knew none).
  final List<bool> renderFactCards = [];
  final List<int?> renderViewCounts = [];

  // Every render ask's Hook teaser and End card
  // standings, in order (wave 89): the toggles as the
  // sheet handed them in.
  final List<bool> renderHookTeasers = [];
  final List<bool> renderEndCards = [];

  // Every render ask's captions placement, in order
  // (wave 90): the sheet's choice as it handed it in.
  final List<DirectClipCaptionPlacement> renderCaptionPlacements = [];

  // Every render ask's Layout choice, in order
  // (wave 91): the sheet's choice as it handed it in.
  final List<DirectClipLayoutChoice> renderLayoutChoices = [];

  // Every render ask's caption-size override, in
  // order (wave 93): the sheet's standing override
  // as it handed it in (null = the style's size).
  final List<CaptionSize?> renderCaptionSizes = [];

  // The starts of the moments whose made clips carry
  // the canned SRT text (wave 91 — see [fakeSrtText]):
  // a sheet test plants a moment here when it wants
  // its clip to have captions to export.
  final Set<Duration> srtStarts;

  // The starts of the moments whose made clips
  // report they were NOT follow-framed (wave 91)
  // even under the Follow face choice — the
  // no-face-to-follow fallback, for the sheet's
  // fallback-note test.
  final Set<Duration> unfollowedStarts;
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
    BrandKit? brandKit,
    ClipStyle? style,
    String? sourceTitle,
    String? sourceAuthor,
    bool tightenPauses = false,
    bool factCard = false,
    int? sourceViewCount,
    bool hookTeaser = false,
    bool endCard = false,
    DirectClipCaptionPlacement captionPlacement =
        DirectClipCaptionPlacement.standard,
    DirectClipLayoutChoice layoutChoice = DirectClipLayoutChoice.auto,
    CaptionSize? captionSizeOverride,
  }) async {
    // Remember the ask for the test's assertions.
    renderAsks.add((moment, title));
    renderBrands.add(brandKit);
    renderStyles.add(style);
    renderSourceFacts.add((sourceTitle, sourceAuthor));
    renderTightens.add(tightenPauses);
    renderFactCards.add(factCard);
    renderViewCounts.add(sourceViewCount);
    renderHookTeasers.add(hookTeaser);
    renderEndCards.add(endCard);
    renderCaptionPlacements.add(captionPlacement);
    renderLayoutChoices.add(layoutChoice);
    renderCaptionSizes.add(captionSizeOverride);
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
      throw const DirectClipException('This moment could not be made (fake).');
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
      // Wave 91: the follow flag stands when this
      // render was handed the Follow face choice (and
      // its face check did not fail, and the test did
      // not plant the moment as unfollowed), and the
      // canned SRT text rides the moments planted in
      // [srtStarts].
      followFramed:
          renderLayoutChoices.last == DirectClipLayoutChoice.followFace &&
              !faceCheckFailedStarts.contains(moment.start) &&
              !unfollowedStarts.contains(moment.start),
      captionsSrt: srtStarts.contains(moment.start) ? fakeSrtText : null,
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

// The canned SRT text a FakeDirectClipService clip
// carries when its moment's start stands in the
// service's srtStarts (wave 91): a real, well-formed
// two-cue file, so the sheet's export flow runs
// against honest text.
const String fakeSrtText = '1\n'
    '00:00:01,000 --> 00:00:03,500\n'
    'the burst moment lands here\n'
    '\n'
    '2\n'
    '00:00:04,000 --> 00:00:06,000\n'
    'and the crowd goes wild\n';

// A ClipSrtExporter that never writes or shares
// anything (wave 91): it records every clip it was
// asked to export and answers a canned path, so the
// sheet's "Captions (.srt)" flow runs without a
// file ever being written. Pass [error] to make the
// export fail with it instead.
class FakeClipSrtExporter implements ClipSrtExporter {
  FakeClipSrtExporter({this.error});

  // When set, export() throws this instead of
  // answering.
  final Object? error;

  // Every clip this exporter was asked for, in
  // order.
  final List<MadeClip> asks = [];

  @override
  Future<String> export({required MadeClip clip}) async {
    // Remember the ask for the test's assertions.
    asks.add(clip);
    // The planted failure, when the test asked for
    // one.
    final failure = error;
    if (failure != null) throw failure;
    // The canned answer: where the file would stand.
    return '${clip.filePath}.srt';
  }
}

// A CoverService that never grabs or draws anything
// real (wave 87): its grabs and composes write the
// dummy 1x1 PNG where a file is expected (the editor
// DECODES what it is handed for its preview, so junk
// bytes would surface as an image error), its saves
// answer a canned Gallery location, and every call is
// recorded for assertions.
class FakeCoverService implements CoverService {
  FakeCoverService(this.dir, {this.composeError, this.saveError});

  // The folder the dummy grabs and covers are written
  // into.
  final Directory dir;

  // When set, composeCover() throws this instead of
  // answering (the editor's failure line).
  final Object? composeError;

  // When set, saveCover() throws this instead of
  // answering (the editor's save failure line).
  final Object? saveError;

  // Every frame grab ask, in order: the path, the
  // second and the long-side cap.
  final List<(String, Duration, int?)> grabAsks = [];

  // Every compose ask, in order: the path, the second,
  // the title, the accent and whether a kit rode along.
  final List<(String, Duration, String, int, bool)> composeAsks = [];

  // Every save ask's path, in order.
  final List<String> saveAsks = [];

  // Every share ask's path, in order.
  final List<String> shareAsks = [];

  @override
  Future<String> grabFrame({
    required String videoPath,
    required Duration at,
    int? maxLongSide,
  }) async {
    // Remember the ask for the test's assertions.
    grabAsks.add((videoPath, at, maxLongSide));
    // The dummy frame: a real 1x1 PNG's bytes.
    final file = File('${dir.path}/cover_grab_${grabAsks.length}.png');
    await file.writeAsBytes(_onePixelPng);
    return file.path;
  }

  @override
  Future<String> composeCover({
    required String videoPath,
    required Duration at,
    required String title,
    required int accentArgb,
    BrandKit? brandKit,
  }) async {
    // Remember the ask for the test's assertions.
    composeAsks.add((videoPath, at, title, accentArgb, brandKit != null));
    // The planted failure, when one is set.
    final failure = composeError;
    if (failure != null) throw failure;
    // The dummy cover: a real 1x1 PNG's bytes, where a
    // composed cover would stand.
    final file = File('${dir.path}/cover_fake_${composeAsks.length}.png');
    await file.writeAsBytes(_onePixelPng);
    return file.path;
  }

  @override
  Future<String> saveCover(String pngPath) async {
    // Remember the ask for the test's assertions.
    saveAsks.add(pngPath);
    // The planted failure, when one is set.
    final failure = saveError;
    if (failure != null) throw failure;
    // The canned Gallery location, in the saver's own
    // human shape.
    return 'Pictures/Editor/Editor_Cover_20261206_120000.png';
  }

  @override
  Future<void> shareCover(String pngPath) async {
    // Remember the ask for the test's assertions.
    shareAsks.add(pngPath);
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
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0A,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0x00,
  0x01,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0x0D,
  0x0A,
  0x2D,
  0xB4,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
];

// The canned facts the fake source answers a fetch
// with (wave 85: these helpers used to live in the
// deleted editor screen's file, where the shell's
// tests first needed them; fakes.dart is their home
// now): one 720p MP4 option, a 12:34 video on a fake
// channel.
// The canned channel a FakeClipperSource answers a
// channel fetch with (wave 86): a named channel with
// three recent videos — two finished, one live — so
// the channel screen and the queue tests can stand on
// every row kind at once.
ClipperChannelInfo fakeClipperChannel(String channelUrl) {
  return const ClipperChannelInfo(
    name: 'Fake Channel',
    avatarUrl: '',
    subscriberCount: 12300,
    videos: [
      ClipperChannelVideo(
        videoId: 'chanvideo01',
        title: 'First Fake Video',
        duration: Duration(minutes: 10, seconds: 5),
        viewCount: 45200,
        thumbnailUrl: '',
        isLive: false,
      ),
      ClipperChannelVideo(
        videoId: 'chanvideo02',
        title: 'Second Fake Video',
        duration: Duration(minutes: 3, seconds: 40),
        viewCount: null,
        thumbnailUrl: '',
        isLive: false,
      ),
      ClipperChannelVideo(
        videoId: 'chanlive001',
        title: 'Fake Live Stream',
        duration: Duration.zero,
        viewCount: 300,
        thumbnailUrl: '',
        isLive: true,
      ),
    ],
  );
}

ClipperVideoInfo fakeClipperInfo(String videoId) {
  return ClipperVideoInfo(
    videoId: videoId,
    title: 'Fake Stream Title',
    author: 'Fake Channel',
    duration: const Duration(minutes: 12, seconds: 34),
    thumbnailUrl: '',
    options: const [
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
          videoCodec: 'avc1.640028',
          audioCodec: 'mp4a.40.2',
        ),
      ),
    ],
  );
}

// The wave-66 quality facts: three options — a 1080p
// pair (picture + sound parts, MP4, about 200 MB in
// all), a 720p MP4 file (about 45 MB) and a 360p WebM
// file (about 12 MB), tallest first.
ClipperVideoInfo fakeClipperQualityInfo(String videoId) {
  return ClipperVideoInfo(
    videoId: videoId,
    title: 'Fake Stream Title',
    author: 'Fake Channel',
    duration: const Duration(minutes: 12, seconds: 34),
    thumbnailUrl: '',
    options: const [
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
          videoCodec: 'avc1.640032',
        ),
        audioPart: ClipperStreamCandidate(
          kind: ClipperStreamKind.audioOnly,
          width: 0,
          height: 0,
          sizeBytes: 10 * 1024 * 1024,
          container: 'm4a',
          audioCodec: 'mp4a.40.2',
          isDefaultAudio: true,
        ),
      ),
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
          videoCodec: 'avc1.640028',
          audioCodec: 'mp4a.40.2',
        ),
      ),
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
          videoCodec: 'vp09.00.10.08',
          audioCodec: 'opus',
        ),
      ),
    ],
  );
}

class FakeClipperSource implements ClipperSource {
  FakeClipperSource(this.dir);

  // The folder the dummy downloads are written into.
  final Directory dir;

  // The facts the next fetch answers with (the canned ones
  // when null). A test may plant its own to vary the card.
  ClipperVideoInfo? info;

  // When set, fetchInfo throws this instead of answering.
  ClipperException? fetchError;

  // The channel facts the next channel fetch answers
  // with (the canned ones when null) (wave 86).
  ClipperChannelInfo? channelInfo;

  // When set, fetchChannel throws this instead of
  // answering (wave 86).
  ClipperException? channelError;

  // Video ids whose downloads fail with a canned
  // refusal (wave 86): the queue's failure tests plant
  // one bad apple among good ones.
  final Set<String> failDownloadIds = {};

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

  // Every channel URL this source was asked to fetch,
  // in order (wave 86).
  final List<String> fetchedChannelUrls = [];

  @override
  Future<ClipperChannelInfo> fetchChannel(String channelUrl) async {
    // Remember the ask for the test's assertions.
    fetchedChannelUrls.add(channelUrl);
    // A planted failure wins over the canned facts.
    final error = channelError;
    if (error != null) throw error;
    return channelInfo ?? fakeClipperChannel(channelUrl);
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
    // A planted failure ends the download with it: the
    // source-wide one, or this video's own (wave 86 —
    // the queue tests plant one bad apple by id).
    final error =
        _source.downloadError ??
        (_source.failDownloadIds.contains(_info.videoId)
            ? const ClipperException(
                ClipperErrorKind.unavailable,
                'This video is unavailable (fake).',
              )
            : null);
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
      '${_source.dir.path}/${_info.videoId}_fake.${option.fileExtension}',
    );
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
      '${_source.dir.path}/${_info.videoId}_fake.${option.fileExtension}',
    );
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
      const ClipperException(ClipperErrorKind.cancelled, 'Download cancelled.'),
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
      '${sourcePath.split('/').last}',
    );
    File(sourcePath).copySync(copy.path);
    return copy.path;
  }
}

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
    final storedPath = '${dir.path}/sound_fake_${addAsks.length}_$displayName';
    File(storedPath).writeAsBytesSync(const [4, 5, 6]);
    entries.insert(
      0,
      MySoundEntry(path: storedPath, name: displayName, duration: duration),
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

// A fake Match a Look reader (wave 89): answers the
// planted measurement for any reference, records the
// asks, and throws the planted failure when one is
// set — so the match screen's flows (and the sheet's
// hand-off) run without a real video.
class FakeLookService implements LookService {
  // The measurement every measure answers (the
  // test's plant; a neutral one by default).
  LookMeasurement measurement = const LookMeasurement(
    accentArgb: 0xFFFF0000,
    grade: null,
    monochrome: false,
    meanSaturation: 0.8,
    warmth: 0.0,
    brightness: 0.5,
    colourName: 'strong red',
    toneName: 'neutral',
  );

  // The failure measure throws, when planted.
  Object? measureError;

  // Every measure ask, in order: the file and the
  // length it was handed.
  final List<(String, Duration)> measureAsks = [];

  @override
  Future<LookMeasurement> measure({
    required String filePath,
    required Duration duration,
  }) async {
    // Remember the ask for the test's assertions.
    measureAsks.add((filePath, duration));
    // The planted failure, when one is set.
    final failure = measureError;
    if (failure != null) throw failure;
    return measurement;
  }
}

// A fake pasted-link reference fetcher (wave 89):
// answers the planted reference for any link,
// records the asks, and throws the planted failure
// when one is set.
class FakeLookReferenceFetcher implements LookReferenceFetcher {
  // The reference every download answers.
  LookReference reference = const LookReference(
    filePath: '/tmp/fake-reference.mp4',
    title: 'A Reference Video',
    duration: Duration(seconds: 60),
  );

  // The failure downloadLink throws, when planted.
  Object? fetchError;

  // Every link asked for, in order.
  final List<String> fetchAsks = [];

  @override
  Future<LookReference> downloadLink(String url) async {
    // Remember the ask for the test's assertions.
    fetchAsks.add(url);
    // The planted failure, when one is set.
    final failure = fetchError;
    if (failure != null) throw failure;
    return reference;
  }
}

// ---------------------------------------------------------------------
// Wave 92 — the AI doubles
// ---------------------------------------------------------------------

// Wraps [text] the way a Gemini generateContent
// answer wraps its model text, for the fake HTTP
// client's canned 200s.
String geminiAnswerBody(String text) => jsonEncode({
  'candidates': [
    {
      'content': {
        'parts': [
          {'text': text},
        ],
      },
    },
  ],
});

// A fake AiHttpClient (wave 92): records every
// request (URL, headers, body) and answers from
// the planted queue — [responses] in order, or a
// default 200 carrying [answerText] as the model
// text. Plant [error] to throw it instead (the
// network failure's shape). NO live call ever
// happens in the suite.
class FakeAiHttpClient implements AiHttpClient {
  FakeAiHttpClient({this.answerText = '[]'});

  // The model text the default 200 answers with.
  String answerText;

  // Planted answers, consumed in order before the
  // default is used.
  final List<AiHttpResponse> responses = [];

  // The failure to throw instead of answering.
  Object? error;

  // Every request seen: its URL, headers and body.
  final List<({Uri url, Map<String, String> headers, String body})>
  requests = [];

  @override
  Future<AiHttpResponse> postJson(
    Uri url,
    Map<String, String> headers,
    String body,
  ) async {
    requests.add((url: url, headers: headers, body: body));
    final failure = error;
    if (failure != null) throw failure;
    if (responses.isNotEmpty) return responses.removeAt(0);
    return AiHttpResponse(200, geminiAnswerBody(answerText));
  }
}

// A fake MomentAi (wave 92) for the sheet and
// Settings tests: canned outcomes and failures for
// both doors, a canned key check, and every ask
// recorded.
class FakeMomentAi implements MomentAi {
  // The picking outcome / failure the pick door
  // answers with.
  AiPickOutcome pickOutcome = const AiPickOutcome(moments: [], dropped: 0);
  AiException? pickError;

  // The topic outcome / failure.
  AiPickOutcome topicOutcome = const AiPickOutcome(moments: [], dropped: 0);
  AiException? topicError;

  // The key check's answer.
  AiKeyCheck keyCheck = AiKeyCheck.works;

  // Every pick ask: the count and how many
  // segments it was handed.
  final List<({int count, int segments})> pickAsks = [];

  // Every topic ask: the topic text.
  final List<String> topicAsks = [];

  // Every key tested.
  final List<String> testedKeys = [];

  @override
  Future<AiKeyCheck> testKey(String apiKey) async {
    testedKeys.add(apiKey);
    return keyCheck;
  }

  @override
  Future<AiPickOutcome> pickMoments({
    required String apiKey,
    required List<RecognizedSegment> segments,
    required Duration sourceDuration,
    required int count,
  }) async {
    pickAsks.add((count: count, segments: segments.length));
    final failure = pickError;
    if (failure != null) throw failure;
    return pickOutcome;
  }

  @override
  Future<AiPickOutcome> findTopicMoments({
    required String apiKey,
    required List<RecognizedSegment> segments,
    required Duration sourceDuration,
    required String topic,
    required int count,
  }) async {
    topicAsks.add(topic);
    final failure = topicError;
    if (failure != null) throw failure;
    return topicOutcome;
  }
}

// A fake TemplatePreviewRenderer (wave 93):
// records every ask (template + the kit accent in
// force) and writes a tiny real PNG where the
// preview was asked for, so the sheet's cards can
// stand in widget tests without the title
// renderer's fonts.
class FakeTemplatePreviewRenderer implements TemplatePreviewRenderer {
  // Every ask: the template's id and the kit
  // accent handed in (null = the template's own).
  final List<({String templateId, int? kitAccentArgb})> asks = [];

  // The failure to throw instead of drawing.
  Object? error;

  @override
  Future<String> render({
    required PodcastTemplate template,
    required String outputPath,
    int? kitAccentArgb,
  }) async {
    asks.add((templateId: template.id, kitAccentArgb: kitAccentArgb));
    final failure = error;
    if (failure != null) throw failure;
    // A 1x1 transparent PNG.
    await File(outputPath).writeAsBytes(const [
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00,
      0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00,
      0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89,
      0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63,
      0x00, 0x01, 0x00, 0x00, 0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4,
      0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60,
      0x82,
    ]);
    return outputPath;
  }
}
