// direct_clip_service.dart — PlayCut Direct Clips'
// working half (wave 80): analyses one downloaded video
// into proposed moments, and renders the ticked moments
// into finished 9:16 clips.
//
// THE PIPELINE.
//   Analyse: the video's loudness is measured second by
//   second (the Wave 76 route — MomentFinder.measure)
//   and its speech is heard by the phone's own
//   recogniser (the caption seam — CaptionRecognizer),
//   then the pure tiered search (engine/direct_clip_
//   moments.dart — the standing loudness line, then the
//   loudest-parts fallback, wave 81) shapes and scores
//   the moments. Speech that
//   cannot be heard — no words in the video, or a phone
//   that cannot listen (no on-device service, a language
//   pack the phone does not hold) — never fails the
//   analysis: the moments fall back to loudness alone
//   and the answer carries the plain-words note saying
//   why, which the sheet prints. Only a cancelled
//   listen or a file that cannot be listened to at all
//   ends the analysis without moments.
//   Render (per ticked moment): a frame at the moment's
//   peak is read for a face (engine/face_finder.dart).
//   A face earns the GTA6 split — the moment's window is
//   cut out and baked through the Clipper Layout (wave
//   67: facecam on top, the frame below) — and the
//   title then sits ON the layout's seam with the
//   captions just under it. No face (or no face reader
//   on this device): the full frame stands over the
//   blurred fill the Background choice provides, the
//   title at the top, the captions under it. Either way
//   the clip is ONE ordinary export of a one-clip
//   project through the standing builder — the title in
//   the Clipper heading style, the captions in the
//   Clipper caption look (word by word, the spoken word
//   lit), the sound evened out to the app's loudness
//   target — so a direct clip is framed, captioned and
//   levelled exactly the way the app's own exports are.
//
// Everything runs on the phone: no upload, no account,
// no API key, no AI. The original video is never
// touched — renders are new files in the files folder's
// direct_clips subfolder, and the scratch (the window
// cut, the drawn PNGs, the grabbed frame) lives in a
// work subfolder that is deleted when the render ends,
// however it ends.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/background_settings.dart';
import '../models/captions.dart';
import '../models/clip.dart';
import '../models/direct_clip.dart';
import '../models/facecam_box.dart';
import '../models/project.dart';
import '../models/title_settings.dart';
import 'caption_recognizer.dart';
import 'direct_clip_moments.dart';
import 'face_finder.dart';
import 'ffmpeg_command_builder.dart';
import 'ffmpeg_kit_runner.dart';
import 'ffmpeg_runner.dart';
import 'layout_geometry.dart';
import 'layout_service.dart';
import 'media_probe.dart';
import 'moment_finder.dart';
import 'title_png.dart';

/// A Direct Clips failure with the real reason in
/// [message] (a refusal's plain words, or ffmpeg's own).
/// toString() returns just the message, like
/// LayoutException.
class DirectClipException implements Exception {
  /// The real reason, exactly as it was reported.
  final String message;

  const DirectClipException(this.message);

  @override
  String toString() => message;
}

/// The work was cancelled by the user: not a failure,
/// and reported as its own kind so the sheet can say
/// "cancelled" instead of showing an error (the scene
/// bake's SceneCancelled, restated).
class DirectClipCancelled implements Exception {
  const DirectClipCancelled();

  @override
  String toString() => 'Cancelled.';
}

/// The user's hand on the work's brake: the sheet
/// creates one per analysis/render, its Cancel button
/// calls [cancel], and the service reads [isCancelled]
/// at every checkpoint between stages.
class DirectClipToken {
  bool _cancelled = false;

  /// True once [cancel] has been called.
  bool get isCancelled => _cancelled;

  /// Asks the work to stop at its next checkpoint.
  void cancel() => _cancelled = true;
}

/// Progress as the work reports it: a 0.0–1.0 fraction
/// of the whole job, and the stage's plain-words name.
typedef DirectClipProgress = void Function(double fraction, String stage);

/// What every Direct Clips service must be able to do.
abstract class DirectClipService {
  /// Looks through the whole video at [sourcePath]
  /// ([duration] long) and answers the proposed
  /// moments (see the file header for the speech
  /// fallback's honesty rule). [language] is the
  /// language the recogniser is asked for — exactly
  /// that language, never quietly another (the caption
  /// seam's rule). Throws a DirectClipCancelled when
  /// [token] is cancelled, and a DirectClipException
  /// with the real reason when the video cannot be
  /// listened to at all.
  Future<DirectClipAnalysis> analyse({
    required String sourcePath,
    required Duration duration,
    required CaptionLanguage language,
    required DirectClipToken token,
    required DirectClipProgress onProgress,
  });

  /// Grabs one frame of the video at [videoPath], at
  /// [at] into it, as a JPEG in the direct-clips
  /// folder, and answers its path — the picture the
  /// sheet's moment rows and the render's face reading
  /// stand on. The caller owns the file and deletes it
  /// when done. Throws a DirectClipException with the
  /// real reason when the frame cannot be grabbed.
  Future<String> grabFrame({
    required String videoPath,
    required Duration at,
  });

  /// Renders ONE [moment] of the video at [sourcePath]
  /// (a [sourceWidth]x[sourceHeight] frame,
  /// [sourceDuration] long) into a finished 9:16 clip
  /// wearing [title] (the user's edited words; '' wears
  /// no title). Reports progress through [onProgress];
  /// stops with a DirectClipCancelled when [token] is
  /// cancelled; throws a DirectClipException with the
  /// real reason when the render cannot be made.
  Future<MadeClip> render({
    required String sourcePath,
    required int sourceWidth,
    required int sourceHeight,
    required Duration sourceDuration,
    required ClipMoment moment,
    required String title,
    required DirectClipToken token,
    required DirectClipProgress onProgress,
  });

  /// Stops an in-flight analysis's listening NOW (the
  /// token alone only stops it between stages): the
  /// recogniser's pending ask answers 'cancelled',
  /// which the analysis turns into DirectClipCancelled.
  void cancelListening();

  /// Stops a running ffmpeg stage NOW (the token alone
  /// only stops the render between stages). On Android
  /// this cancels the ffmpeg-kit session; elsewhere it
  /// is a no-op and the token's checkpoints do the
  /// stopping.
  void cancelCurrentRun();
}

/// Picks the platform's service, mirroring the other
/// createDefault* factories: the platform runner, probe
/// and listeners, the platform's files folder. A screen
/// that already owns some of the seams hands them in,
/// so the work runs through the screen's own seams (the
/// scene baker's habit).
DirectClipService createDefaultDirectClipService({
  FfmpegRunner? runner,
  MediaProbe? probe,
  MomentFinder? momentFinder,
  CaptionRecognizer? recognizer,
  FaceFinder? faceFinder,
  ClipLayoutService? layoutService,
}) {
  // The runner the stages share (the recogniser's chunk
  // extractions ride it too, like the captions sheet's).
  final sharedRunner = runner ?? createDefaultRunner();
  return AppDirectClipService(
    runner: sharedRunner,
    probe: probe ?? createDefaultProbe(),
    momentFinder: momentFinder ?? createDefaultMomentFinder(),
    recognizer:
        recognizer ?? createDefaultCaptionRecognizer(runner: sharedRunner),
    faceFinder: faceFinder ?? createDefaultFaceFinder(),
    layoutService: layoutService ??
        AppClipLayoutService(runner: sharedRunner, probe: probe ?? createDefaultProbe()),
    runCanceller:
        (!kIsWeb && Platform.isAndroid) ? cancelAllFfmpegKitSessions : null,
  );
}

/// The production service: runs the file header's
/// pipeline through the platform seams.
class AppDirectClipService implements DirectClipService {
  /// The platform channel that answers the app's
  /// folders. The name must match MainActivity.kt
  /// exactly.
  static const MethodChannel _channel = MethodChannel('editor/storage');

  /// The executor every ffmpeg stage runs through.
  final FfmpegRunner runner;

  /// The prober the finished clip's facts are read with.
  final MediaProbe probe;

  /// The loudness measurer (the Wave 76 route).
  final MomentFinder momentFinder;

  /// The speech listener (the caption seam).
  final CaptionRecognizer recognizer;

  /// The face reader (ML Kit on the phone).
  final FaceFinder faceFinder;

  /// The Layout baker the face path stacks through.
  final ClipLayoutService layoutService;

  /// Draws the title and caption PNGs (the export's own
  /// renderer — a clip's overlays are drawn by the same
  /// hand as every export's).
  final TitlePngRenderer titleRenderer;

  /// The files-folder answer, injected by tests (null =
  /// ask the platform).
  final Future<String?> Function()? _filesDirOverride;

  /// Stops the platform's running ffmpeg work, when the
  /// platform has such a brake (Android's kit sessions);
  /// null elsewhere.
  final void Function()? runCanceller;

  AppDirectClipService({
    required this.runner,
    required this.probe,
    required this.momentFinder,
    required this.recognizer,
    required this.faceFinder,
    required this.layoutService,
    TitlePngRenderer? titleRenderer,
    Future<String?> Function()? filesDirPath,
    this.runCanceller,
  })  : titleRenderer = titleRenderer ?? TitlePngRenderer(),
        _filesDirOverride = filesDirPath;

  /// The app's private files folder, asked from the
  /// platform. A platform that cannot answer answers
  /// null — the work then refuses plainly: a clip
  /// written into a guessed folder (Dart's systemTemp
  /// is the app's code cache on Android, which the
  /// system may clear) would silently break later,
  /// which is worse than not making it (the Layout
  /// service's reasoning).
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

  /// The direct-clips folder inside the files folder,
  /// created when missing — the finished clips' home,
  /// and the scratch's. Null when the files folder
  /// itself is unknown.
  Future<Directory?> _clipsFolder() async {
    final files = await _filesDir();
    if (files == null) return null;
    final folder = Directory('$files/direct_clips');
    await folder.create(recursive: true);
    return folder;
  }

  @override
  void cancelListening() => recognizer.cancel();

  @override
  void cancelCurrentRun() => runCanceller?.call();

  @override
  Future<DirectClipAnalysis> analyse({
    required String sourcePath,
    required Duration duration,
    required CaptionLanguage language,
    required DirectClipToken token,
    required DirectClipProgress onProgress,
  }) async {
    // A video with no length has nothing to look
    // through — refuse it in plain words rather than
    // reporting "no moments" for a video never read.
    if (duration <= Duration.zero) {
      throw const DirectClipException(
        'This video has no length to look through.',
      );
    }
    // Stage one: the loudness, second by second, over
    // the whole file (the Wave 76 measurement exactly).
    onProgress(0, 'Listening for the loud moments…');
    final List<double> series;
    try {
      series = await momentFinder.measure(
        sourcePath,
        start: Duration.zero,
        duration: duration,
      );
    } catch (e) {
      // The measurer's own words (ffmpeg's, through it).
      throw DirectClipException('$e');
    }
    // A cancel asked during the measurement lands here.
    if (token.isCancelled) throw const DirectClipCancelled();
    // Stage two: the speech. Its failures divide by
    // kind (see the file header): a cancelled listen
    // ends the analysis; no-words and cannot-listen
    // fall back to loudness alone WITH the reason kept;
    // a real extraction failure is a failure.
    onProgress(0.4, 'Listening to the words…');
    var segments = const <RecognizedSegment>[];
    var speechFound = false;
    String? speechNote;
    try {
      segments = await recognizer.recognize(
        sourcePath: sourcePath,
        windowStart: Duration.zero,
        windowLength: duration,
        language: language,
        onProgress: (heard) =>
            onProgress(0.4 + 0.55 * heard, 'Listening to the words…'),
      );
      speechFound = true;
    } on CaptionRecognitionException catch (e) {
      switch (e.code) {
        case 'cancelled':
          // The user's own stop, through the listener.
          throw const DirectClipCancelled();
        case 'noWords':
          // The video simply holds no words the listener
          // could hear: loudness alone, said plainly.
          speechNote = 'No words could be heard in this '
              'video, so these moments are picked from '
              'loudness alone.';
        case 'noService':
        case 'noOnDevice':
        case 'languageNotDownloaded':
        case 'languageNotSupported':
        case 'noPermission':
          // The phone could not listen: the recogniser's
          // own words (the language-pack wording lives
          // there), then the fallback's plain statement.
          speechNote = '${e.message} These moments are '
              'picked from loudness alone.';
        default:
          // A real failure (the audio could not be
          // extracted, the listener broke): named, and
          // the analysis ends — inventing moments over a
          // broken listen would be a lie.
          throw DirectClipException(e.message);
      }
    }
    // A cancel asked during the listening lands here.
    if (token.isCancelled) throw const DirectClipCancelled();
    // The picking itself: pure, over the two signals —
    // the tiered search (wave 81): the standing loudness
    // line first, the loudest-parts fallback when no
    // second clears it, with the tier it used carried
    // into the answer so the sheet can say so.
    onProgress(0.97, 'Picking the moments…');
    final search = searchClipMoments(
      seriesDb: series,
      segments: segments,
      duration: duration,
    );
    onProgress(1, 'Done');
    return DirectClipAnalysis(
      moments: search.moments,
      speechFound: speechFound,
      speechNote: speechNote,
      evenlyLoud: search.usedTier2,
    );
  }

  @override
  Future<String> grabFrame({
    required String videoPath,
    required Duration at,
  }) async {
    // The frame's home: the direct-clips folder.
    final folder = await _clipsFolder();
    if (folder == null) {
      throw const DirectClipException(
        'There is no room on this phone to keep the clips.',
      );
    }
    // The frame's path: stamped, so two grabs never
    // overwrite each other (a row's thumbnail may still
    // be standing when the render grabs its own).
    final outputPath = '${folder.path}/frame_'
        '${DateTime.now().millisecondsSinceEpoch}.jpg';
    // The grab: seek to the moment, take one frame.
    final result = await runner.run(
      [
        '-ss', FfmpegCommandBuilder.seconds(at),
        '-i', videoPath,
        '-frames:v', '1',
        '-q:v', '3',
        outputPath,
      ],
      outputPath: outputPath,
    );
    if (!result.success) {
      throw DirectClipException(result.errorMessage);
    }
    return outputPath;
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
    // The clips' home (and the scratch's parent).
    final folder = await _clipsFolder();
    if (folder == null) {
      throw const DirectClipException(
        'There is no room on this phone to keep the clips.',
      );
    }
    // This render's stamp: its output and its scratch
    // both wear it, so two renders never collide.
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final outputPath = '${folder.path}/clip_$stamp.mp4';
    // The scratch folder: the window cut and the drawn
    // PNGs. Deleted when the render ends, however it
    // ends (the finally below) — the finished clip and
    // the Layout bake live outside it, in their own
    // permanent homes.
    final work = Directory('${folder.path}/work_$stamp');
    await work.create(recursive: true);
    try {
      return await _renderInner(
        sourcePath: sourcePath,
        sourceWidth: sourceWidth,
        sourceHeight: sourceHeight,
        sourceDuration: sourceDuration,
        moment: moment,
        title: title,
        token: token,
        onProgress: onProgress,
        work: work,
        outputPath: outputPath,
      );
    } finally {
      // The scratch goes, spent either way.
      try {
        await work.delete(recursive: true);
      } catch (_) {
        // Already gone: nothing to clean.
      }
    }
  }

  // The render itself, inside [work]'s scratch (see
  // render, which owns the folder and its cleanup).
  Future<MadeClip> _renderInner({
    required String sourcePath,
    required int sourceWidth,
    required int sourceHeight,
    required Duration sourceDuration,
    required ClipMoment moment,
    required String title,
    required DirectClipToken token,
    required DirectClipProgress onProgress,
    required Directory work,
    required String outputPath,
  }) async {
    // ---- the framing: face split or full frame --------
    // The face reading stands only when the frame's
    // size is known and the source is not already tall
    // (the Layout bake refuses tall sources — a tall
    // video is already the clip's shape, and its full
    // frame is the honest framing).
    onProgress(0.03, 'Looking for a face…');
    FacecamBox? faceBox;
    LayoutGeometry? geometry;
    if (sourceWidth > 0 &&
        sourceHeight > 0 &&
        !layoutIsAlreadyTall(sourceWidth, sourceHeight)) {
      // The frame at the moment's peak: the face, if
      // one stands in this moment, stands there.
      String? framePath;
      try {
        framePath = await grabFrame(
          videoPath: sourcePath,
          at: moment.peakAt,
        );
        // The reading itself. A reader that cannot
        // answer (no detector on this device, an
        // unreadable frame) is NOT a failure: the clip
        // takes the full-frame framing, the honest
        // fallback — never a guessed face box.
        final face = await faceFinder.findFace(imagePath: framePath);
        if (face != null) {
          // The crop the face asks for, and the layout
          // it makes (the seam's place is read off the
          // geometry below).
          faceBox = face.toFacecamBox();
          geometry = computeLayoutGeometry(
            sourceWidth: sourceWidth,
            sourceHeight: sourceHeight,
            box: faceBox,
          );
        }
      } on FaceFinderException {
        // No reading: full frame (see above).
        faceBox = null;
        geometry = null;
      } on DirectClipException {
        // The grab itself failed: also full frame —
        // the render below will meet the same file and
        // report its own real error if it is truly
        // unreadable.
        faceBox = null;
        geometry = null;
      } finally {
        // The grabbed frame is spent either way.
        if (framePath != null) {
          try {
            await File(framePath).delete();
          } catch (_) {
            // Already gone: nothing to clean.
          }
        }
      }
    }
    if (token.isCancelled) throw const DirectClipCancelled();

    // The picture the export will frame, and where the
    // title and captions stand on it:
    //   face split — the baked layout file (its whole
    //     file is the moment), the title centred ON the
    //     seam, the captions just under the seam;
    //   full frame — the source itself, windowed by the
    //     export's trim, over the blurred fill; the
    //     title at the top in its standing place, the
    //     captions just under it.
    final String clipPath;
    final Duration clipSourceDuration;
    final Duration trimStart;
    final Duration trimEnd;
    final bool faceLayout;
    final double? titleCentreFraction;
    final double captionsTopFraction;
    if (geometry != null && faceBox != null) {
      // Cut the moment's window out of the source…
      onProgress(0.14, 'Cutting the moment…');
      final windowPath = '${work.path}/window.mp4';
      final cut = await runner.run(
        windowCutArgs(sourcePath, moment, windowPath),
        outputPath: windowPath,
        totalDuration: moment.length,
      );
      if (!cut.success) {
        throw DirectClipException(cut.errorMessage);
      }
      if (token.isCancelled) throw const DirectClipCancelled();
      // …then stack it through the Layout bake.
      onProgress(0.3, 'Stacking the face layout…');
      final LayoutResult baked;
      try {
        baked = await layoutService.bake(
          sourcePath: windowPath,
          sourceWidth: sourceWidth,
          sourceHeight: sourceHeight,
          sourceDuration: moment.length,
          box: faceBox,
        );
      } on LayoutException catch (e) {
        // The bake's refusal, in its own words.
        throw DirectClipException(e.message);
      }
      clipPath = baked.filePath;
      clipSourceDuration = baked.duration;
      trimStart = Duration.zero;
      trimEnd = baked.duration;
      faceLayout = true;
      // The seam, as a fraction of the tall frame: the
      // title's centre sits on it, the captions' top a
      // breath under it.
      final seam = geometry.camHeight / layoutOutHeight;
      titleCentreFraction = seam;
      captionsTopFraction = seam + 0.055;
    } else {
      clipPath = sourcePath;
      clipSourceDuration = sourceDuration;
      trimStart = moment.start;
      trimEnd = moment.end;
      faceLayout = false;
      // The title takes its standing top place (the
      // position's own y — no fraction named), and the
      // captions stand just under where a large top
      // title rests: its 6% margin plus its height and
      // a breath.
      titleCentreFraction = null;
      captionsTopFraction = 0.17;
    }

    // ---- the overlays: title + word-by-word captions --
    onProgress(0.48, 'Drawing the title and captions…');
    // The title: the user's words in the Clipper
    // heading style, standing for the whole clip. An
    // empty title draws nothing (the moment had no
    // words and the user typed none — no invented
    // words, ever).
    final titleSettings = TitleSettings(
      text: title,
      position: TitlePosition.top,
      size: TitleSize.large,
      style: TitleStyle.clipper,
      timing: TitleTiming.wholeVideo,
    );
    TitleOverlay? titleOverlay;
    if (titleSettings.hasTitle) {
      final pngPath = await titleRenderer.render(
        settings: titleSettings,
        exportWidth: layoutOutWidth,
        outputPath: '${work.path}/title.png',
      );
      titleOverlay = TitleOverlay(
        pngPath: pngPath,
        position: TitlePosition.top,
        timing: TitleTiming.wholeVideo,
        yFraction: titleCentreFraction,
      );
    }
    // The captions: the moment's heard cues, re-based
    // onto the clip (its start becomes zero), in the
    // Clipper look — drawn by the export's own caption
    // renderer, one PNG per highlight window so the
    // spoken word lights as it is spoken (the editor's
    // _renderCaptions clipper branch, mirrored).
    final shifted = [
      for (final segment in moment.segments)
        segment.shifted(-moment.start),
    ];
    final cues = groupCaptionCues(shifted, timelineStart: Duration.zero);
    final captionSettings = CaptionSettings(
      enabled: true,
      lines: cues,
      style: const CaptionStyle(
        look: CaptionLook.clipper,
        size: CaptionSize.large,
      ),
    );
    final captionOverlays = await _captionOverlays(
      captionSettings,
      moment.length,
      work.path,
      captionsTopFraction,
    );
    if (token.isCancelled) throw const DirectClipCancelled();

    // ---- the export itself ----------------------------
    // A one-clip project on the tall canvas: the clip
    // (the baked layout, or the source windowed by its
    // trim), the blurred fill behind a full frame (a
    // face layout already fills its canvas, so its
    // background choice never shows), the title and
    // captions above, and the sound evened out to the
    // app's loudness target — the export's own
    // loudnorm, the way every evened export is made.
    final project = Project(
      clips: [
        Clip(
          id: 'direct-clip',
          sourcePath: clipPath,
          fileName: clipPath.split('/').last,
          sourceDuration: clipSourceDuration,
          trimStart: trimStart,
          trimEnd: trimEnd,
          sourceWidth: faceLayout ? layoutOutWidth : sourceWidth,
          sourceHeight: faceLayout ? layoutOutHeight : sourceHeight,
          hasAudio: true,
        ),
      ],
      canvas: CanvasPreset.portrait916,
      quality: ExportQuality.p1080,
      background: faceLayout
          ? const BackgroundSettings()
          : const BackgroundSettings(fill: BackgroundFill.blur),
      title: titleSettings,
      captions: captionSettings,
      evenOutLoudness: true,
    );
    final args = FfmpegCommandBuilder().build(
      project: project,
      outputPath: outputPath,
      title: titleOverlay,
      captions: captionOverlays,
    );
    onProgress(0.58, 'Making the clip…');
    final result = await runner.run(
      args,
      outputPath: outputPath,
      totalDuration: moment.length,
      onProgress: (made) =>
          onProgress(0.58 + 0.4 * made, 'Making the clip…'),
    );
    if (!result.success) {
      throw DirectClipException(result.errorMessage);
    }
    // The finished file's true facts, for the result.
    final MediaInfo info;
    try {
      info = await probe.probe(outputPath);
    } catch (e) {
      // The clip was made but cannot be read back: say
      // so with the prober's own words.
      throw DirectClipException(
        'The clip was made but could not be read back: $e',
      );
    }
    onProgress(1, 'Done');
    return MadeClip(
      filePath: outputPath,
      title: title,
      duration: info.duration,
      width: info.width,
      height: info.height,
      hasAudio: info.hasAudio,
      faceLayout: faceLayout,
    );
  }

  // The export's caption PNGs for one clip: one per
  // caption line the clip will show, drawn through the
  // TITLE renderer in the Clipper caption look — one
  // PNG per highlight window when the line carries word
  // timings (each window's PNG lights its own word), one
  // whole-line PNG when it does not. The lines used are
  // the settings' own export set (linesForDuration), so
  // the drawn captions are exactly the heard cues. Every
  // overlay names [topFraction] — the captions stand
  // just under the clip's title (see _renderInner).
  Future<List<CaptionOverlay>> _captionOverlays(
    CaptionSettings captions,
    Duration clipLength,
    String workDir,
    double topFraction,
  ) async {
    // Nothing to draw: no captions at all.
    if (!captions.hasCaptions) return const [];
    // The clip's length in fractional seconds.
    final totalSeconds = clipLength.inMilliseconds / 1000;
    // The lines that will show, in order, windows
    // pinned to the clip.
    final lines = captions.linesForDuration(totalSeconds);
    // One drawn overlay per window, in order.
    final overlays = <CaptionOverlay>[];
    for (var k = 0; k < lines.length; k++) {
      // This line and its highlight windows (empty when
      // the line has no word timings).
      final line = lines[k];
      final windows = captionHighlightWindows(line);
      if (windows.isEmpty) {
        // The whole line, unlit, for its whole window.
        final pngPath = await titleRenderer.renderCaption(
          text: line.text,
          size: captions.style.size.titleSize,
          exportWidth: layoutOutWidth,
          outputPath: '$workDir/caption_$k.png',
        );
        overlays.add(
          CaptionOverlay(
            pngPath: pngPath,
            startSeconds: line.startSeconds,
            endSeconds: line.endSeconds,
            topFraction: topFraction,
          ),
        );
      } else {
        // One PNG per word window, its own word lit.
        for (var w = 0; w < windows.length; w++) {
          final pngPath = await titleRenderer.renderCaption(
            text: line.text,
            size: captions.style.size.titleSize,
            exportWidth: layoutOutWidth,
            highlightWord: w,
            outputPath: '$workDir/caption_${k}_$w.png',
          );
          overlays.add(
            CaptionOverlay(
              pngPath: pngPath,
              startSeconds: windows[w].$1,
              endSeconds: windows[w].$2,
              topFraction: topFraction,
            ),
          );
        }
      }
    }
    return overlays;
  }
}

/// The window cut's argument list: read only the
/// moment's window of the source (input seeking, the
/// builder's own habit) and re-encode it — a
/// frame-accurate cut (a stream copy could only cut at
/// keyframes, and a clip must start on its own first
/// frame) at the export's own quality family, into a
/// plain MP4 the Layout bake then stacks.
List<String> windowCutArgs(
  String sourcePath,
  ClipMoment moment,
  String outputPath,
) {
  return [
    // Read only the moment's window of the file.
    '-ss', FfmpegCommandBuilder.seconds(moment.start),
    '-t', FfmpegCommandBuilder.seconds(moment.length),
    '-i', sourcePath,
    // The picture: the export's encoder settings.
    '-c:v', 'libx264',
    '-preset', 'veryfast',
    '-crf', '18',
    // The sound: re-encoded with the picture (the cut
    // must stay in step with it).
    '-c:a', 'aac',
    '-b:a', '160k',
    // Fast start, like every file the app writes.
    '-movflags', '+faststart',
    outputPath,
  ];
}
