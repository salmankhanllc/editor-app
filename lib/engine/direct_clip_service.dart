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
//   The captions reach that export as ONE pre-rendered
//   strip (wave 83): the caption states are drawn by
//   the export's own renderer exactly as they always
//   were, then composited into a single animated PNG
//   whose frames are the states at 10 frames a second —
//   the band's own height, not the frame's — and the
//   export overlays that one file. The spelling it
//   replaces (one looped full-length input per caption
//   state, in the shared builder) measured 4.8 GB of
//   memory on a 90-word clip in the wave 82 audit and
//   died on sal's phone mid-render; the strip's graph
//   holds one small stream instead, however many words
//   the moment carries.
//
// Everything runs on the phone: no upload, no account,
// no API key, no AI. The original video is never
// touched — renders are new files in the files folder's
// direct_clips subfolder, and the scratch (the window
// cut, the drawn PNGs, the grabbed frame) lives in a
// work subfolder that is deleted when the render ends,
// however it ends.
//
//   The brand (wave 84): when the sheet hands the render
// the user's My Brand kit, the clip wears it — the kit's
// logo in the kit's placing (one extra input, the
// builder's standing logo step), the kit's accent colour
// where the Clipper look's accent yellow would stand
// (the title's border and shouted words, the captions'
// lit word), and the kit's default track under the
// sound through the builder's standing music mix. A kit
// piece whose file has left the phone is skipped, never
// fatal — the logo's rule in the editor, carried here.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/audio_settings.dart';
import '../models/background_settings.dart';
import '../models/captions.dart';
import '../models/clip.dart';
import '../models/clip_style.dart';
import '../models/direct_clip.dart';
import '../models/facecam_box.dart';
import '../models/project.dart';
import '../models/title_settings.dart';
import '../storage/brand_store.dart';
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
  /// When [maxLongSide] is given, the frame is scaled
  /// down (never up) so its long side is at most that
  /// many pixels — the face reading's grabs ask for
  /// this (wave 82): the model only ever needs a small
  /// frame, and a full-size one is memory pressure the
  /// reading never asked for.
  Future<String> grabFrame({
    required String videoPath,
    required Duration at,
    int? maxLongSide,
  });

  /// Renders ONE [moment] of the video at [sourcePath]
  /// (a [sourceWidth]x[sourceHeight] frame,
  /// [sourceDuration] long) into a finished 9:16 clip
  /// wearing [title] (the user's edited words; '' wears
  /// no title). Reports progress through [onProgress];
  /// stops with a DirectClipCancelled when [token] is
  /// cancelled; throws a DirectClipException with the
  /// real reason when the render cannot be made.
  ///
  /// [brandKit] is the user's My Brand kit (wave 84), when
  /// the sheet's "Use my brand" switch stands on: the clip
  /// wears the kit's logo in the kit's own placing, the
  /// kit's accent colour in its title and captions, and
  /// the kit's default track under its sound — each piece
  /// only when the kit holds it and its file is still on
  /// the phone. Null (every caller that does not pass it)
  /// renders exactly as before the kit existed.
  ///
  /// [style] is the Make Clips style the user picked
  /// (wave 85, models/clip_style.dart): a data package
  /// the render reads its title/caption/framing knobs
  /// from. Null renders the Classic standing look —
  /// byte-for-byte the clip this app has always made.
  /// When both are handed in, the kit's accent wins
  /// over the style's (the kit is the user's own
  /// colour, chosen over any preset).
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

  /// Whether the face reader has failed in this
  /// service's lifetime (wave 82): once the reader
  /// errors — the grab, the channel, the model — it is
  /// not asked again. A reader that cannot run does not
  /// heal mid-batch, and every later render asking it
  /// would pay a frame grab and a model run for the
  /// same failure; worse, on the feature's first phone
  /// run this step is where the app died, so a reader
  /// that has failed once is treated as a reader this
  /// phone does not have. Every render it is skipped
  /// for reports MadeClip.faceCheckFailed, so the sheet
  /// can say why the clips are framed full-frame.
  bool _faceReaderBroken = false;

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
    int? maxLongSide,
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
    // The grab: seek to the moment, take one frame —
    // scaled down to the asked cap when one is given
    // (the scale keeps the frame's shape and never
    // grows it: the long side is capped, the short side
    // follows).
    final result = await runner.run(
      [
        '-ss', FfmpegCommandBuilder.seconds(at),
        '-i', videoPath,
        '-frames:v', '1',
        '-q:v', '3',
        if (maxLongSide != null) ...[
          '-vf',
          "scale=w='if(gt(iw,ih),min($maxLongSide,iw),-2)'"
              ":h='if(gt(iw,ih),-2,min($maxLongSide,ih))'",
        ],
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
    BrandKit? brandKit,
    ClipStyle? style,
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
        brandKit: brandKit,
        style: style,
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
  // [brandKit] is the My Brand kit the clip wears (wave
  // 84 — see the abstract render's note), or null for a
  // plain clip.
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
    required BrandKit? brandKit,
    required ClipStyle? style,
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
    // Whether THIS render's face reading could not run
    // (wave 82): the reader errored here, or it had
    // already broken earlier in the batch and was not
    // asked again. It rides out on the MadeClip so the
    // sheet can print its one-line note — a clip framed
    // full-frame because the reader FAILED must not
    // look the same as one where no face stood.
    var faceCheckFailed = false;
    if (sourceWidth > 0 &&
        sourceHeight > 0 &&
        !layoutIsAlreadyTall(sourceWidth, sourceHeight) &&
        // A style that asks for the full frame always
        // (wave 85's Clean) never runs the reading at
        // all: the framing is its choice, not a
        // failure, so the flag below stays down.
        style?.layout != ClipLayoutPreference.fullFrame) {
      if (_faceReaderBroken) {
        // The reader already failed in this batch: it
        // is not asked again (see the field's note).
        // This clip is framed full-frame, and the flag
        // says the reader is why.
        faceCheckFailed = true;
      } else {
        // The frame at the moment's peak: the face, if
        // one stands in this moment, stands there. The
        // grab is asked SMALL (wave 82): the model only
        // ever needs a small frame — a full-size one is
        // memory pressure the reading never asked for.
        String? framePath;
        try {
          framePath = await grabFrame(
            videoPath: sourcePath,
            at: moment.peakAt,
            maxLongSide: 480,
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
        } catch (_) {
          // ANY failure in the face reading — the grab
          // (a DirectClipException), the reader (a
          // FaceFinderException), or a surprise neither
          // name covers — lands here (wave 82: this
          // catch used to name only the two known kinds,
          // and anything else escaped and failed the
          // whole clip). The clip is framed full-frame,
          // the flag is set, and the reader is not
          // trusted again in this batch.
          faceBox = null;
          geometry = null;
          faceCheckFailed = true;
          _faceReaderBroken = true;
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
    // The accent in force for this clip (wave 85): the
    // kit's own colour when a kit stands (wave 84's
    // rule — the user's own colour beats any preset),
    // else the picked style's, else null — the
    // renderer's standing yellow.
    final accentArgb = brandKit?.accent?.argb ?? style?.accentArgb;
    // The title: the user's words in the style the
    // user picked, standing for as long as the style
    // says. An empty title draws nothing (the moment
    // had no words and the user typed none — no
    // invented words, ever). No style handed in = the
    // Classic standing knobs, exactly as before.
    final titleSettings = TitleSettings(
      text: title,
      position: TitlePosition.top,
      size: style?.titleSize ?? TitleSize.large,
      style: style?.titleStyle ?? TitleStyle.clipper,
      timing: style?.titleTiming ?? TitleTiming.wholeVideo,
    );
    TitleOverlay? titleOverlay;
    if (titleSettings.hasTitle) {
      final pngPath = await titleRenderer.render(
        settings: titleSettings,
        exportWidth: layoutOutWidth,
        outputPath: '${work.path}/title.png',
        // The accent in force (see above): the heading's
        // border and its shouted words wear it instead
        // of the standing yellow. Null draws the yellow,
        // as always.
        clipperAccentArgb: accentArgb,
      );
      titleOverlay = TitleOverlay(
        pngPath: pngPath,
        position: TitlePosition.top,
        timing: titleSettings.timing,
        yFraction: titleCentreFraction,
      );
    }
    // The captions: the moment's heard cues, re-based
    // onto the clip (its start becomes zero), in the
    // Clipper look — drawn by the export's own caption
    // renderer, one PNG per highlight window so the
    // spoken word lights as it is spoken (the editor's
    // _renderCaptions clipper branch, mirrored), then
    // composited into ONE timed strip for the export
    // (wave 83 — see _captionStrip: the per-window PNGs
    // as separate export inputs were the memory bomb
    // the wave 82 audit measured).
    final shifted = [
      for (final segment in moment.segments)
        segment.shifted(-moment.start),
    ];
    final cues = groupCaptionCues(shifted, timelineStart: Duration.zero);
    final captionSettings = CaptionSettings(
      enabled: true,
      lines: cues,
      style: CaptionStyle(
        look: CaptionLook.clipper,
        size: style?.captionSize ?? CaptionSize.large,
      ),
    );
    final captionStrip = await _captionStrip(
      captions: captionSettings,
      momentLength: moment.length,
      timelineLength: trimEnd - trimStart,
      workDir: work.path,
      topFraction: captionsTopFraction,
      // The accent in force (see the title above): the
      // lit word wears it instead of the standing
      // yellow, when a kit or a style named one.
      highlightArgb: accentArgb,
    );
    if (token.isCancelled) throw const DirectClipCancelled();

    // ---- the brand the clip wears (wave 84) ---------
    // The kit's logo, in the kit's own placing, when the
    // kit holds one and its file is still on the phone
    // (a vanished file skips the logo, never the clip —
    // the editor's logo rule). The builder adds it as
    // ONE extra input, the standing logo step.
    LogoOverlay? brandLogo;
    final kitLogoPath = brandKit?.logoPath;
    if (brandKit != null &&
        kitLogoPath != null &&
        File(kitLogoPath).existsSync()) {
      brandLogo = LogoOverlay(
        filePath: kitLogoPath,
        position: brandKit.logoPosition,
        sizePercent: brandKit.logoSizePercent,
        opacity: brandKit.logoOpacity,
      );
    }
    // The kit's default track, when the kit names one and
    // its file is still on the phone: the one-clip
    // project below carries it as its music, mixed by
    // the builder's standing music graph (at the music
    // settings' own half volume, under the clip's sound).
    AudioSettings brandAudio = const AudioSettings();
    final kitMusicPath = brandKit?.musicPath;
    if (brandKit != null &&
        kitMusicPath != null &&
        File(kitMusicPath).existsSync()) {
      brandAudio = AudioSettings(
        musicPath: kitMusicPath,
        musicName: brandKit.musicName,
      );
    }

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
      // The kit's default track (wave 84), or no music
      // at all — the plain AudioSettings — when no kit
      // (or no track) stands.
      audio: brandAudio,
    );
    final args = FfmpegCommandBuilder().build(
      project: project,
      outputPath: outputPath,
      title: titleOverlay,
      captionStrip: captionStrip,
      // The kit's logo (wave 84), or none.
      logo: brandLogo,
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
      faceCheckFailed: faceCheckFailed,
    );
  }

  // The clip's captions as ONE pre-rendered strip
  // (wave 83): the states are drawn exactly as the
  // per-line export always drew them — one PNG per
  // caption line the clip will show, through the TITLE
  // renderer in the Clipper caption look, one PNG per
  // highlight window when the line carries word timings
  // (each window's PNG lights its own word), one
  // whole-line PNG when it does not — and then ONE
  // ffmpeg pass composites the states, at their own
  // times, into a single animated PNG at the band's own
  // size (see captionStripArgs / captionStripSegments).
  // The export then overlays that one file through the
  // builder's strip spelling instead of reading every
  // state as its own full-length looped input — the
  // graph the wave 82 audit measured at 4.8 GB on a
  // 90-word clip. The lines used are the settings' own
  // export set (linesForDuration over the MOMENT's
  // length), so the strip's words are exactly the heard
  // cues; the strip's total length covers the export's
  // own timeline ([timelineLength] — the baked file's
  // length on the face path, the moment's on the full
  // frame path). Null when the clip has no captions to
  // show: the export then names no captions at all, the
  // way it always has.
  Future<CaptionStripOverlay?> _captionStrip({
    required CaptionSettings captions,
    required Duration momentLength,
    required Duration timelineLength,
    required String workDir,
    required double topFraction,
    // The My Brand accent (wave 84): the lit word's
    // colour, when the kit names one. Null draws the
    // standing accent yellow.
    required int? highlightArgb,
  }) async {
    // Nothing to draw: no captions at all.
    if (!captions.hasCaptions) return null;
    // The lines that will show, in order, windows
    // pinned to the moment.
    final lines = captions.linesForDuration(
      momentLength.inMilliseconds / 1000,
    );
    if (lines.isEmpty) return null;

    // The states, in the lines' order: each line's
    // drawn PNG(s) with the window each stands for.
    final states = <CaptionStripState>[];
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
          highlightArgb: highlightArgb,
        );
        states.add(
          CaptionStripState(
            pngPath: pngPath,
            startMs: (line.startSeconds * 1000).round(),
            endMs: (line.endSeconds * 1000).round(),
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
            highlightArgb: highlightArgb,
          );
          states.add(
            CaptionStripState(
              pngPath: pngPath,
              startMs: (windows[w].$1 * 1000).round(),
              endMs: (windows[w].$2 * 1000).round(),
            ),
          );
        }
      }
    }
    if (states.isEmpty) return null;

    // The strip's canvas: as wide and as tall as the
    // largest state (the renderer draws every state at
    // the export width; heights vary with the words).
    // Shorter states are padded UNDER their words by
    // the encode, so every state's top — where its
    // letters stand — stays the strip's top, and the
    // export's one placement puts every word exactly
    // where the per-state overlays put it.
    var stripWidth = 0;
    var stripHeight = 0;
    for (final state in states) {
      final size = await pngSizeOf(state.pngPath);
      if (size == null) {
        // A state that cannot be read back cannot be
        // composited: name it and stop, the render's
        // honesty rule.
        throw DirectClipException(
          'A drawn caption could not be read back: ${state.pngPath}',
        );
      }
      if (size.$1 > stripWidth) stripWidth = size.$1;
      if (size.$2 > stripHeight) stripHeight = size.$2;
    }

    // The blank the strip's quiet stretches show,
    // drawn by the renderer like every other state.
    final gapPath = await titleRenderer.renderBlank(
      width: stripWidth,
      height: stripHeight,
      outputPath: '$workDir/caption_gap.png',
    );

    // The strip's timeline: the states and the blanks
    // between them, covering the export's timeline.
    final segments = captionStripSegments(
      states: states,
      gapPath: gapPath,
      coverMs: timelineLength.inMilliseconds,
    );
    if (segments.isEmpty) return null;

    // The concat list the encode reads: each segment's
    // file and its length, then the last file named
    // once more with no length — the concat demuxer
    // only honours the final entry's length when the
    // file is listed again after it (measured on the
    // real ffmpeg; the encode's own -t cap keeps the
    // repeated tail from stretching the strip).
    final listPath = '$workDir/captions.txt';
    final list = StringBuffer();
    for (final segment in segments) {
      list
        ..writeln("file '${segment.$1}'")
        ..writeln(
          'duration '
          '${FfmpegCommandBuilder.seconds(
            Duration(milliseconds: segment.$2),
          )}',
        );
    }
    list.writeln("file '${segments.last.$1}'");
    await File(listPath).writeAsString(list.toString());

    // The encode: one pass, the states composited at
    // the strip's own size and rate.
    final stripPath = '$workDir/captions.apng';
    final totalMs = segments.fold<int>(0, (sum, s) => sum + s.$2);
    final result = await runner.run(
      captionStripArgs(
        listPath: listPath,
        width: stripWidth,
        height: stripHeight,
        total: Duration(milliseconds: totalMs),
        outputPath: stripPath,
      ),
      outputPath: stripPath,
      totalDuration: Duration(milliseconds: totalMs),
    );
    if (!result.success) {
      throw DirectClipException(result.errorMessage);
    }
    return CaptionStripOverlay(
      filePath: stripPath,
      topFraction: topFraction,
    );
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

/// The caption strip's frame rate (wave 83): ten frames
/// a second — a word boundary lands within one 100 ms
/// tick of its true moment, finer than a word's own
/// shortest stand, and the strip stays a tenth the size
/// of a full-rate copy of the band.
const int captionStripFps = 10;

/// One drawn caption state for the strip (wave 83): the
/// PNG the renderer drew (a line, or a line with one
/// word lit) and the stretch of the clip it stands for,
/// in milliseconds from the clip's start.
class CaptionStripState {
  /// The drawn state's file.
  final String pngPath;

  /// When the state appears, milliseconds from the
  /// clip's start.
  final int startMs;

  /// When the state leaves, the same clock.
  final int endMs;

  const CaptionStripState({
    required this.pngPath,
    required this.startMs,
    required this.endMs,
  });
}

/// The caption strip's timeline (wave 83): [states] in
/// time order, with the blank ([gapPath]) filling every
/// stretch no state covers, as (file, length in
/// milliseconds) segments covering [0, total) with no
/// gaps and no overlaps. The total is the longest of
/// [coverMs] (the export timeline the strip must span)
/// and the last state's end, rounded UP to the strip's
/// 100 ms frame tick — a strip a hair SHORTER than the
/// video would let the export's :shortest=1 cut the
/// video's own tail, so the strip always covers.
///
/// Overlaps resolve the model's own way (a later line
/// draws over an earlier one): a state is cut where the
/// next state starts, and a state the next one fully
/// covers never appears. A state with no stretch of its
/// own (its end at or before its start) is dropped
/// before the walk — it could never show, and it must
/// not cut the state beneath it (the builder's pinning
/// drops such lines the same way). Pure and static —
/// the service feeds it the drawn states, the tests
/// feed it numbers.
List<(String, int)> captionStripSegments({
  required List<CaptionStripState> states,
  required String gapPath,
  required int coverMs,
}) {
  // The states that can show at all (see the note
  // above); nothing drawable: no strip.
  final drawable = [
    for (final state in states)
      if (state.endMs > state.startMs) state,
  ];
  if (drawable.isEmpty) return const [];

  // The states in time order. Dart's sort is not
  // stable, so the sort key carries the original index:
  // two states starting together keep the list's order,
  // and the cut rule below then lets the LATER one win,
  // the draw order's own rule.
  final order = [for (var i = 0; i < drawable.length; i++) i];
  order.sort((a, b) {
    final byStart = drawable[a].startMs.compareTo(drawable[b].startMs);
    return byStart != 0 ? byStart : a.compareTo(b);
  });
  final sorted = [for (final i in order) drawable[i]];

  // The strip's total length: the longest reach it
  // must cover, rounded up to the frame tick.
  var reach = coverMs;
  for (final state in sorted) {
    if (state.endMs > reach) reach = state.endMs;
  }
  if (reach <= 0) return const [];
  final tickMs = 1000 ~/ captionStripFps;
  final total = reach % tickMs == 0
      ? reach
      : reach + (tickMs - reach % tickMs);

  // The walk: a blank wherever no state stands, each
  // state for its visible stretch.
  final segments = <(String, int)>[];
  var cursor = 0;
  for (var i = 0; i < sorted.length; i++) {
    final state = sorted[i];
    // This state's visible end: its own end, cut by
    // the next state's start, and never past the total.
    final nextStart = i + 1 < sorted.length ? sorted[i + 1].startMs : total;
    var end = state.endMs < nextStart ? state.endMs : nextStart;
    if (end > total) end = total;
    // The quiet stretch before this state, if any.
    if (state.startMs > cursor) {
      segments.add((gapPath, state.startMs - cursor));
      cursor = state.startMs;
    }
    // The state's own stretch, if any of it shows.
    if (end > cursor) {
      segments.add((state.pngPath, end - cursor));
      cursor = end;
    }
  }
  // The quiet stretch after the last state, if any.
  if (cursor < total) {
    segments.add((gapPath, total - cursor));
  }
  return segments;
}

/// The caption strip encode's argument list (wave 83):
/// the concat list at [listPath] (the states and blanks
/// with their lengths, written by the service) read as
/// one timed stream, every frame normalised to the
/// strip's [width]x[height] — states are padded UNDER
/// their words with transparency, so a shorter state's
/// letters keep the strip's top — converted to the
/// strip's frame rate ON THE OUTPUT side (the fps
/// FILTER drops the demuxer's early frames, measured on
/// the real ffmpeg; the output rate with cfr sync
/// honours every segment's span), encoded as an
/// animated PNG with its alpha kept whole (the sticker
/// encode's codec, wave 78 — the app's proven alpha
/// carrier), and capped at exactly [total] (the concat
/// demuxer's repeated last entry would otherwise
/// stretch the tail past it, measured the same way).
List<String> captionStripArgs({
  required String listPath,
  required int width,
  required int height,
  required Duration total,
  required String outputPath,
}) {
  return [
    // The states' list, read as one timed stream
    // (absolute paths inside it need the safe flag).
    '-f', 'concat',
    '-safe', '0',
    '-i', listPath,
    // Every frame the strip's own size, its words at
    // the top: RGBA first (the pad's transparency is an
    // alpha, not a colour), then the pad under them.
    '-vf', 'format=rgba,pad=$width:$height:0:0:color=0x00000000',
    // The strip's rate, set where the frames leave
    // (see the note above), held constant.
    '-r', '$captionStripFps',
    '-vsync', 'cfr',
    // The animated PNG codec, its alpha kept whole.
    '-c:v', 'apng',
    '-pix_fmt', 'rgba',
    // Exactly the strip's length, no tail past it.
    '-t', FfmpegCommandBuilder.seconds(total),
    outputPath,
  ];
}

/// A PNG's (width, height), read from its header
/// (wave 83): the strip's canvas is sized from the
/// drawn states' real sizes, and a PNG's size stands
/// in its first 24 bytes — the signature, then the
/// IHDR chunk's width and height, big-endian. Null
/// when the file cannot be read or is not a PNG: the
/// caller names that plainly instead of guessing.
Future<(int, int)?> pngSizeOf(String path) async {
  RandomAccessFile? raf;
  try {
    raf = await File(path).open();
    final header = await raf.read(24);
    // The signature (0x89 'PNG') and the IHDR name
    // must stand where the format puts them.
    if (header.length < 24 ||
        header[0] != 0x89 ||
        header[1] != 0x50 || // P
        header[2] != 0x4E || // N
        header[3] != 0x47 || // G
        header[12] != 0x49 || // I
        header[13] != 0x48 || // H
        header[14] != 0x44 || // D
        header[15] != 0x52) {
      // R
      return null;
    }
    // A big-endian 32-bit read at [at].
    int read32(int at) =>
        (header[at] << 24) |
        (header[at + 1] << 16) |
        (header[at + 2] << 8) |
        header[at + 3];
    return (read32(16), read32(20));
  } catch (_) {
    // Unreadable is an answer, like a wrong shape.
    return null;
  } finally {
    await raf?.close();
  }
}
