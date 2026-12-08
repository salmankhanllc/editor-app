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
//
//   Cut the Pauses (wave 87): when the sheet's toggle
// stands, the render first hears the moment's long
// silences (engine/silence_finder.dart) and cuts them
// out into a jump-cut file (engine/clip_tightener.dart),
// then renders THAT file with the moment remapped
// through the cut map — words inside a cut pause drop,
// later words shift — so the captions stay in sync.
// Tightening always frames the full frame: the face
// bake works on the untightened window's timing, so
// the two never combine. With the toggle off, nothing
// in this file's render changes at all.
//
//   The Fact Card (wave 88): when the sheet's toggle
// stands, the render also builds the animated fact
// card (engine/fact_card.dart) — the showcase
// samples' spec card, carrying only facts the app
// truly knows about the source video (its title,
// channel, view count, length, frame size, and this
// moment's place in it), its view count counting up
// — drawn frame by frame and composited into ONE
// band-sized animated strip, the caption strip's own
// economy, which the export lays over its window as
// one extra input. Its window is computed on the
// length the viewer sees (the tightened length when
// the pauses were cut), so the card describes the
// clip it actually stands in.
//
//   The Hook Teaser (wave 89): when the sheet's
// toggle stands, the render first cuts the moment's
// peak — its loudest two seconds — into a teaser
// file that PLAYS THE PEAK FIRST and then the whole
// moment (engine/clip_teaser.dart), and renders THAT
// file with the moment remapped (its start at zero,
// its peak and words shifted by the teaser length),
// so every timing — the captions, the title's
// window, the fact card's, the zoom's punch — speaks
// teaser time honestly: nothing stands over the
// teaser itself, and the moment's beats land a
// teaser-length later, the peak included at its
// natural place. The teaser is cut AFTER any
// tightening, from the timeline the viewer will
// actually hear. With the toggle off — or on but
// with no honest span to tease from — the render is
// exactly the one from before the toggle existed.
//
//   The End Card (wave 89): when the sheet's toggle
// stands and the card has something honest to carry
// — the source video's CHANNEL name, or the user's
// brand-kit logo while its file is still on the
// phone — the export renders to a scratch file and
// the render then appends a two-second closing card
// (the title renderer's end-card hand: the channel's
// name and the kit's logo on a solid frame — the
// CREATOR'S sign-off, never a PlayCut mark) as a
// short segment joined by one concat. The finished
// clip is longer by exactly the card's length, and
// its probed facts say so. A toggle standing over a
// video with neither name nor logo makes no card —
// the sheet disables its toggle in that case before
// any render is asked.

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
import '../models/video_filter.dart';
import '../storage/brand_store.dart';
import 'caption_recognizer.dart';
import 'clip_teaser.dart';
import 'clip_tightener.dart';
import 'direct_clip_moments.dart';
import 'face_finder.dart';
import 'face_track.dart';
import 'fact_card.dart';
import 'ffmpeg_command_builder.dart';
import 'ffmpeg_kit_runner.dart';
import 'ffmpeg_runner.dart';
import 'layout_geometry.dart';
import 'layout_service.dart';
import 'media_probe.dart';
import 'moment_finder.dart';
import 'silence_finder.dart';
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

/// Where a Direct Clip's captions STAND on the frame
/// (wave 90): the sheet's captions choice, handed to
/// every render. The placement moves the caption BAND
/// and nothing else — the strip's states, their
/// timings and the words are exactly the ones the
/// standing render draws; only the band's top on the
/// finished frame changes.
enum DirectClipCaptionPlacement {
  /// The standing place: just under the title on the
  /// full frame, just under the seam on the face
  /// split — the place captions have always stood.
  /// A render handed this (or nothing) builds
  /// byte-for-byte the arguments it built before the
  /// choice existed.
  standard,

  /// The band centred on the frame's own middle —
  /// the current short-form look. It stands only on
  /// the full-frame framing: on the face split the
  /// middle of the frame is where the face stands,
  /// so a split clip keeps the split's own caption
  /// place (the sheet's choice line says so in the
  /// open, before any render is asked).
  centre,
}

/// How a Direct Clip's picture is FRAMED (wave 91):
/// the sheet's Layout choice, handed to every
/// render. The wording is honest about what the
/// phone can do: the frame can follow a FACE (the
/// face reader's readings) — never "the speaker",
/// which no on-device reading here can know.
enum DirectClipLayoutChoice {
  /// The standing behaviour: a face standing in the
  /// moment splits the frame (the Layout bake);
  /// otherwise the whole picture stands over the
  /// blurred fill. A render handed this (or nothing)
  /// builds byte-for-byte the arguments it built
  /// before the choice existed.
  auto,

  /// The 9:16 window FOLLOWS the main face across
  /// the moment (engine/face_track.dart). It loses
  /// to a style that zooms or holds the full frame
  /// (the sheet's line says so before any render is
  /// asked), and with no face to follow it falls
  /// back to [auto]'s outcome, with the fallback
  /// standing on the made clip (MadeClip
  /// .followFramed stays false).
  followFace,

  /// The whole picture over the blurred fill,
  /// always: the face reading never runs.
  fullFrame,
}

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
  ///
  /// [sourceTitle] and [sourceAuthor] (wave 86) are
  /// the SOURCE VIDEO'S OWN title and its channel's
  /// name, when the caller knows them: a style with a
  /// title card (Showcase) opens the clip with them.
  /// Null/empty = not known — the card then simply
  /// does not stand; no words are ever invented for
  /// it. They change nothing for a style without a
  /// card.
  ///
  /// [tightenPauses] (wave 87) is the sheet's "Cut the
  /// pauses" choice: when it stands, the moment's long
  /// silences are found and cut out first (a jump-cut
  /// file the rest of the render then treats as its
  /// source), and every timing — the captions' words,
  /// the peak, the length — is remapped through the
  /// cut map so the finished clip stays in sync.
  /// Tightening always frames the FULL frame (the cut
  /// is made on the window itself; the face split's
  /// bake works on the untightened window's timing, so
  /// the two never combine — the sheet says so on the
  /// toggle's own line). False — the default, and every
  /// caller that does not pass it — renders exactly as
  /// before the toggle existed.
  ///
  /// [factCard] (wave 88) is the sheet's "Fact card"
  /// choice: when it stands, the clip carries the
  /// animated fact card (engine/fact_card.dart) — the
  /// source video's own known facts in an animated
  /// card early in the clip, the view count counting
  /// up. The facts are the ones this render is handed:
  /// [sourceTitle] and [sourceAuthor] (above), the
  /// source's length and this moment's place in it,
  /// the downloaded file's probed frame size, and
  /// [sourceViewCount] — the view count the extractor
  /// stated for the source video, or null when it
  /// stated none (the card then simply carries no
  /// views row; no count is ever invented). A card
  /// that cannot stand — fewer than two known facts,
  /// or a clip too short to hold one — does not ride,
  /// and the render is otherwise unchanged: the sheet
  /// disables its toggle in the too-few-facts case
  /// before any render is asked. False — the default,
  /// and every caller that does not pass it — renders
  /// exactly as before the card existed.
  ///
  /// [hookTeaser] (wave 89) is the sheet's "Hook
  /// teaser" choice: when it stands, the clip opens
  /// with the moment's peak (its loudest two seconds)
  /// as a teaser, then plays the whole moment from
  /// its start — the peak shown twice, the clip
  /// longer by the teaser's length. Every timing in
  /// the render accounts for the shift (see the file
  /// header). A moment with no honest teaser span
  /// (barely longer than the teaser itself) renders
  /// unteased. False — the default — renders exactly
  /// as before the toggle existed.
  ///
  /// [endCard] (wave 89) is the sheet's "End card"
  /// choice: when it stands, the clip ends with a
  /// two-second closing card carrying the source
  /// video's channel ([sourceAuthor]) and the brand
  /// kit's logo when one stands — the creator's own
  /// branding, never the app's mark. The clip grows
  /// by the card's length. A render handed neither a
  /// channel name nor a kit logo makes no card (the
  /// sheet disables its toggle in that case before
  /// any render is asked). False — the default —
  /// renders exactly as before the toggle existed.
  ///
  /// [captionPlacement] (wave 90) is the sheet's
  /// captions choice: where the caption band stands
  /// on the finished frame (see
  /// [DirectClipCaptionPlacement]). It is placement
  /// only — the strip's states and timings are the
  /// standing ones, so the tightening and teaser
  /// shifts above are untouched by it. The centre
  /// place stands only on the full-frame framing;
  /// a clip the face reading splits keeps the
  /// split's own caption place (the sheet says so
  /// on the choice's line). The default — and every
  /// caller that does not pass it — renders exactly
  /// as before the choice existed.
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
    // A caption-size override (wave 93): a Podcast
    // Template may name a size over its style's own
    // (Studio's large over Showcase's medium). Null
    // — every caller that does not pass it — keeps
    // the style's size exactly as always.
    CaptionSize? captionSizeOverride,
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
  SilenceFinder? silenceFinder,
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
    layoutService:
        layoutService ??
        AppClipLayoutService(
          runner: sharedRunner,
          probe: probe ?? createDefaultProbe(),
        ),
    // The pause listener (wave 87): the platform's own,
    // like every other seam here.
    silenceFinder: silenceFinder ?? createDefaultSilenceFinder(),
    runCanceller: (!kIsWeb && Platform.isAndroid)
        ? cancelAllFfmpegKitSessions
        : null,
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

  /// The pause listener (wave 87): hears a moment's
  /// long silences when the render is asked to cut the
  /// pauses (see the abstract render's note).
  final SilenceFinder silenceFinder;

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
    // The pause listener (wave 87) defaults to the
    // platform's own, so a construction that predates
    // the toggle (the tests' many) needs no new seam;
    // a test that exercises tightening hands its fake
    // in here.
    SilenceFinder? silenceFinder,
    TitlePngRenderer? titleRenderer,
    Future<String?> Function()? filesDirPath,
    this.runCanceller,
  }) : silenceFinder = silenceFinder ?? createDefaultSilenceFinder(),
       titleRenderer = titleRenderer ?? TitlePngRenderer(),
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
          speechNote =
              'No words could be heard in this '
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
          speechNote =
              '${e.message} These moments are '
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
      // The FULL recognised words (wave 91): Find a
      // Topic searches these, not only the stretches
      // the moments cover — a topic can be spoken
      // anywhere in the video.
      segments: segments,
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
    final outputPath =
        '${folder.path}/frame_'
        '${DateTime.now().millisecondsSinceEpoch}.jpg';
    // The grab: seek to the moment, take one frame —
    // scaled down to the asked cap when one is given
    // (the scale keeps the frame's shape and never
    // grows it: the long side is capped, the short side
    // follows).
    final result = await runner.run([
      '-ss',
      FfmpegCommandBuilder.seconds(at),
      '-i',
      videoPath,
      '-frames:v',
      '1',
      '-q:v',
      '3',
      if (maxLongSide != null) ...[
        '-vf',
        "scale=w='if(gt(iw,ih),min($maxLongSide,iw),-2)'"
            ":h='if(gt(iw,ih),-2,min($maxLongSide,ih))'",
      ],
      outputPath,
    ], outputPath: outputPath);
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
        sourceTitle: sourceTitle,
        sourceAuthor: sourceAuthor,
        tightenPauses: tightenPauses,
        factCard: factCard,
        sourceViewCount: sourceViewCount,
        hookTeaser: hookTeaser,
        endCard: endCard,
        captionPlacement: captionPlacement,
        layoutChoice: layoutChoice,
        captionSizeOverride: captionSizeOverride,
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
  // plain clip. [sourceTitle] / [sourceAuthor] are the
  // source video's own facts for a style's title card
  // (wave 86 — see the abstract render's note).
  // [tightenPauses] is the Cut the Pauses choice (wave
  // 87 — see the abstract render's note). [factCard]
  // and [sourceViewCount] are the Fact card choice and
  // its counting fact (wave 88 — see the same note).
  // [hookTeaser] and [endCard] are the Hook teaser and
  // End card choices (wave 89 — see the same note).
  // [captionPlacement] is the captions choice (wave
  // 90 — see the same note): it moves only where the
  // caption band stands, decided once the framing
  // below is known. [layoutChoice] is the Layout
  // choice (wave 91 — see the same note): Auto is
  // the standing framing, Follow face samples the
  // moment for a face to follow, Full frame never
  // runs the face reading at all.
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
    required String? sourceTitle,
    required String? sourceAuthor,
    required bool tightenPauses,
    required bool factCard,
    required int? sourceViewCount,
    required bool hookTeaser,
    required bool endCard,
    required DirectClipCaptionPlacement captionPlacement,
    required DirectClipLayoutChoice layoutChoice,
    required CaptionSize? captionSizeOverride,
  }) async {
    // ---- Cut the Pauses (wave 87) -------------------
    // When the toggle stands, the moment is tightened
    // FIRST: its long silences are cut into a new file,
    // and the render then works on THAT file with a
    // remapped moment (its start at zero, its words and
    // peak in tightened time — see _tightenMoment). The
    // framing below therefore never runs the face path
    // for a tightened clip (the toggle's own line in
    // the sheet says the pauses are cut on the full
    // frame). With the toggle off — or on but with no
    // pause long enough to cut — the three render
    // values below are the caller's own, untouched, and
    // the render is exactly the one from before the
    // toggle existed.
    var renderSourcePath = sourcePath;
    var renderSourceDuration = sourceDuration;
    var renderMoment = moment;
    var tightened = false;
    if (tightenPauses) {
      onProgress(0.02, 'Cutting the pauses…');
      final cut = await _tightenMoment(
        sourcePath: sourcePath,
        moment: moment,
        work: work,
        token: token,
      );
      if (cut != null) {
        renderSourcePath = cut.filePath;
        renderSourceDuration = cut.moment.length;
        renderMoment = cut.moment;
        tightened = true;
      }
      if (token.isCancelled) throw const DirectClipCancelled();
    }

    // ---- the Hook Teaser (wave 89) ------------------
    // When the toggle stands, the moment is teased
    // NEXT — after any tightening, so the teaser is
    // cut from the timeline the viewer will actually
    // hear: its peak's two seconds are placed in
    // front of the whole moment in a new file, and
    // the render then works on THAT file with a
    // remapped moment (its start at zero, its peak
    // and words shifted by the teaser length — see
    // _teaserMoment). Every timing below — the
    // captions, the title's window, the fact card's,
    // the zoom's punch — is computed from the
    // remapped moment, so they all speak teaser time
    // honestly. With the toggle off — or on but with
    // no honest span to tease from — the three render
    // values are untouched, exactly as before the
    // toggle existed.
    var teaserLength = Duration.zero;
    if (hookTeaser) {
      onProgress(0.025, 'Cutting the teaser…');
      final teased = await _teaserMoment(
        sourcePath: renderSourcePath,
        moment: renderMoment,
        work: work,
        token: token,
      );
      if (teased != null) {
        renderSourcePath = teased.filePath;
        renderSourceDuration = teased.moment.length;
        renderMoment = teased.moment;
        teaserLength = teased.teaserLength;
      }
      if (token.isCancelled) throw const DirectClipCancelled();
    }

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
    // Whether the picked style keeps the full frame
    // (wave 86): its layout says so, OR it zooms — a
    // zoom moves the whole picture, and on the baked
    // face split it would drag the seam (and the title
    // standing on it) across the frame, so a zooming
    // style frames full-frame whatever its layout word
    // says. (The built-in zoom styles both name
    // fullFrame as well; this keeps the promise for
    // any style defined later.)
    final styleKeepsFullFrame =
        style?.layout == ClipLayoutPreference.fullFrame ||
        (style?.zoom ?? ClipZoomKind.none) != ClipZoomKind.none;
    // ---- Follow Face (wave 91) ----------------------
    // When the sheet's Layout choice asks for it, the
    // moment is SAMPLED for a face to follow before
    // the standing reading is even considered: frames
    // across the (possibly tightened/teased) moment —
    // on that path renderMoment already speaks the
    // remapped timeline, so the crop path is computed
    // on the timeline the viewer will watch — the
    // main face's centre in each, and the smoothed
    // crop path built from them (engine/face_track
    // .dart). A path that stands REPLACES the framing
    // below: no bake, no split — the export's graph
    // crops the travelling window itself. No path
    // (no face in any sampled frame, or no pan room)
    // and the standing framing decides, exactly as
    // Auto would: the fallback is a behaviour, not an
    // error. The choice loses to a full-frame style
    // (above) the same way the standing reading does,
    // and to an already-tall source, which has no
    // width to travel. A reader that FAILS
    // mid-sampling is a different story from no face
    // found: the broken latch is set in
    // _followCropFor, and the flag merged below rides
    // out on the clip so the sheet can say so.
    ClipFollowCrop? followCrop;
    var followReaderFailed = false;
    if (layoutChoice == DirectClipLayoutChoice.followFace &&
        !styleKeepsFullFrame &&
        sourceWidth > 0 &&
        sourceHeight > 0 &&
        !layoutIsAlreadyTall(sourceWidth, sourceHeight)) {
      if (_faceReaderBroken) {
        // The reader already failed in this batch: it
        // is not asked again (the standing rule), and
        // this clip's note will say the reader is why
        // it was not followed.
        followReaderFailed = true;
      } else {
        onProgress(0.03, 'Following the face…');
        final attempt = await _followCropFor(
          sourcePath: renderSourcePath,
          moment: renderMoment,
          sourceWidth: sourceWidth,
          sourceHeight: sourceHeight,
          token: token,
        );
        followCrop = attempt.crop;
        followReaderFailed = attempt.readerFailed;
      }
      if (token.isCancelled) throw const DirectClipCancelled();
    }
    if (sourceWidth > 0 &&
        sourceHeight > 0 &&
        !layoutIsAlreadyTall(sourceWidth, sourceHeight) &&
        // A tightened clip (wave 87) never runs the
        // reading either: the cut was made on the full
        // frame, and the bake's timing is the
        // untightened window's — tighten wins, and the
        // framing choice is the toggle's, not a
        // failure, so the flag below stays down.
        !tightened &&
        // A style that asks for the full frame always
        // (wave 85's Clean) never runs the reading at
        // all: the framing is its choice, not a
        // failure, so the flag below stays down.
        !styleKeepsFullFrame &&
        // Follow Face (wave 91): a crop path that
        // stands IS this clip's framing — the standing
        // reading does not run. (No path standing, and
        // the reading runs as it always has: the
        // fallback IS Auto's outcome.)
        followCrop == null &&
        // The Full frame choice (wave 91): the whole
        // picture was asked for by name — the reading
        // never runs, and the flag below stays down:
        // the framing is the user's choice, not a
        // failure and not a missing face.
        layoutChoice != DirectClipLayoutChoice.fullFrame) {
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
            videoPath: renderSourcePath,
            at: renderMoment.peakAt,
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
    // A follow sampling whose reader failed (wave
    // 91) marks this clip's face check failed, like a
    // failed standing reading does: the sheet's note
    // must not claim "no face could be followed" when
    // the truth is the reader could not look.
    if (followReaderFailed) faceCheckFailed = true;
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
        windowCutArgs(renderSourcePath, renderMoment, windowPath),
        outputPath: windowPath,
        totalDuration: renderMoment.length,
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
          sourceDuration: renderMoment.length,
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
      clipPath = renderSourcePath;
      clipSourceDuration = renderSourceDuration;
      trimStart = renderMoment.start;
      trimEnd = renderMoment.end;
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
    // The opening title card (wave 86), when the
    // picked style wears one AND the source video's
    // own title is known: the card PNG — the video's
    // title and its channel in clean type, drawn by
    // the title renderer at the canvas's own size —
    // and the overlay the export lays over the first
    // seconds. An unknown source title (a picked file
    // whose name the caller did not hand in) leaves
    // the card off entirely: the style never invents
    // words for it. The card is a full-canvas overlay,
    // so it stands on either framing path unchanged.
    TitleCardOverlay? titleCard;
    if ((style?.titleCard ?? false) &&
        (sourceTitle?.trim().isNotEmpty ?? false)) {
      final cardPath = await titleRenderer.renderTitleCard(
        title: sourceTitle!.trim(),
        author: sourceAuthor ?? '',
        width: layoutOutWidth,
        height: layoutOutHeight,
        outputPath: '${work.path}/title_card.png',
        // The card's rule wears the accent in force,
        // like every other accent piece of the clip.
        accentArgb: accentArgb,
      );
      titleCard = TitleCardOverlay(
        pngPath: cardPath,
        seconds: titleCardSeconds,
        // The teaser's shift (wave 89): the card
        // stands over the moment's own opening, past
        // the teaser (0 — the standing spelling —
        // when no teaser stands).
        shiftSeconds: teaserLength.inMilliseconds / 1000,
      );
    }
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
        // While a title card stands (wave 86), the
        // moment's own title waits for the card to
        // leave: it appears at the card's end instead
        // of fighting the card for the opening frame.
        startSeconds: titleCard == null ? 0 : titleCardSeconds,
        // While a Hook Teaser stands (wave 89), the
        // title's whole window shifts by the teaser
        // length: the title names the MOMENT, and the
        // moment only starts when the teaser ends —
        // no title stands over the teaser itself, and
        // a hook title still stands its full measure
        // over the moment (see TitleOverlay
        // .shiftSeconds in the builder).
        shiftSeconds: teaserLength.inMilliseconds / 1000,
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
      for (final segment in renderMoment.segments)
        segment.shifted(-renderMoment.start),
    ];
    final cues = groupCaptionCues(shifted, timelineStart: Duration.zero);
    final captionSettings = CaptionSettings(
      enabled: true,
      lines: cues,
      style: CaptionStyle(
        look: CaptionLook.clipper,
        // The size in force (wave 93): a caller's
        // override when one stands, else the style's
        // own, else the standing large.
        size: captionSizeOverride ?? style?.captionSize ?? CaptionSize.large,
      ),
    );
    // The captions choice (wave 90): the centre place
    // stands only on the full-frame framing — on the
    // face split the frame's middle is where the face
    // stands, so a split clip keeps the split's own
    // caption place (the sheet's choice line says so
    // in the open). The strip build below measures
    // its own band and centres it when this stands;
    // the strip's states and timings are the standing
    // ones either way — placement only.
    final centreCaptions =
        captionPlacement == DirectClipCaptionPlacement.centre && !faceLayout;
    final captionStrip = await _captionStrip(
      captions: captionSettings,
      momentLength: renderMoment.length,
      timelineLength: trimEnd - trimStart,
      workDir: work.path,
      topFraction: captionsTopFraction,
      centreBand: centreCaptions,
      // The accent in force (see the title above): the
      // lit word wears it instead of the standing
      // yellow, when a kit or a style named one.
      highlightArgb: accentArgb,
    );
    if (token.isCancelled) throw const DirectClipCancelled();
    // The centred band's FOOT on the finished frame
    // (wave 90), measured from the strip file itself
    // (its canvas IS the band) and the place the
    // strip will stand at: the fact card below reads
    // it so the card and a centred band never stand
    // on each other. A strip whose size cannot be
    // read leaves it null — the card then keeps its
    // standing place, and nothing fails over a
    // measurement.
    double? captionsFootFraction;
    if (centreCaptions && captionStrip != null) {
      final stripSize = await pngSizeOf(captionStrip.filePath);
      if (stripSize != null) {
        captionsFootFraction =
            (captionStrip.topFraction ?? captionsTopFraction) +
            stripSize.$2 / layoutOutHeight;
      }
    }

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
    // The style's zoom (wave 86), when it names one:
    // spelled by the builder's factories from the
    // moment's own facts — the gentle push-in over the
    // moment's whole length, or the punch at the
    // moment's peak, whose clip-local second is the
    // peak's source second minus the moment's start
    // (the export's clock starts at the moment). It
    // only ever stands on the full-frame path: a
    // zooming style never runs the face reading (see
    // styleKeepsFullFrame above), so faceLayout is
    // false whenever a zoom is spelled — the guard
    // here keeps that true even if the framing rules
    // above ever change.
    ClipZoom? clipZoom;
    if (!faceLayout) {
      clipZoom = switch (style?.zoom ?? ClipZoomKind.none) {
        ClipZoomKind.none => null,
        ClipZoomKind.gentle => ClipZoom.gentle(span: renderMoment.length),
        ClipZoomKind.punch => ClipZoom.punch(
          // The peak's clip-local second, pinned
          // inside the moment (a peak the finder
          // placed at an edge stays at that edge).
          // A tightened render's peak already speaks
          // tightened time (wave 87): the remap moved
          // it with the words.
          atSeconds:
              ((renderMoment.peakAt - renderMoment.start).inMilliseconds / 1000)
                  .clamp(0, renderMoment.length.inMilliseconds / 1000),
        ),
      };
    }
    // ---- the fact card (wave 88) --------------------
    // When the sheet's Fact card toggle stands, the
    // card is built HERE — after the framing and the
    // tightening have settled — because its window is
    // computed on the length the VIEWER sees (the
    // trim's length: the tightened length when the
    // pauses were cut, so the card describes the
    // tightened clip) and its place from the framing
    // this render chose. A card that cannot stand
    // (too few known facts, a clip too short) simply
    // does not ride — see _factCardOverlay and the
    // abstract render's note.
    FactCardOverlay? factCardOverlay;
    if (factCard) {
      factCardOverlay = await _factCardOverlay(
        sourcePath: sourcePath,
        sourceWidth: sourceWidth,
        sourceHeight: sourceHeight,
        sourceDuration: sourceDuration,
        sourceTitle: sourceTitle,
        sourceAuthor: sourceAuthor,
        sourceViewCount: sourceViewCount,
        moment: moment,
        clipSeconds: (trimEnd - trimStart).inMilliseconds / 1000,
        hookTitle:
            (style?.titleTiming ?? TitleTiming.wholeVideo) ==
            TitleTiming.first5s,
        styleHasTitleCard: style?.titleCard ?? false,
        faceLayout: faceLayout,
        captionsTopFraction: captionsTopFraction,
        // The centred caption band's foot (wave 90),
        // when one stands and could be measured: the
        // card starts below it (see _factCardOverlay).
        captionsFootFraction: captionsFootFraction,
        accentArgb: accentArgb,
        work: work,
        // The Hook Teaser's length (wave 89): the
        // card's window shifts by it, so the card
        // stands over the moment — never over the
        // teaser in front of it — while its "moment
        // at" fact still names the moment's place in
        // the SOURCE (see _factCardOverlay).
        teaserSeconds: teaserLength.inMilliseconds / 1000,
      );
      if (token.isCancelled) throw const DirectClipCancelled();
    }
    // ---- the End Card's standing (wave 89) --------
    // Whether this render ends with the closing
    // card: the toggle stands AND the card has
    // something honest to carry — the source video's
    // channel name, or the kit's logo while its file
    // is still on the phone (a vanished file skips
    // the logo, never the clip — the brand rule).
    // Decided here, before the export, because a
    // standing card sends the export to a scratch
    // file first: the card is appended to it below,
    // and only the joined file takes the clip's own
    // path. A toggle standing over a video with
    // neither name nor logo makes no card at all —
    // the sheet disables its toggle in that case
    // before any render is asked.
    final endCardChannel = (sourceAuthor ?? '').trim();
    final endCardLogoPath = brandKit?.logoPath;
    final endCardLogoStands =
        endCardLogoPath != null && File(endCardLogoPath).existsSync();
    final endCardStands =
        endCard && (endCardChannel.isNotEmpty || endCardLogoStands);
    // Where the export itself lands: the clip's own
    // path, or the scratch when a card will be
    // appended to it.
    final exportPath = endCardStands ? '${work.path}/main.mp4' : outputPath;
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
      // The style's grade (wave 86), when it names
      // one: the standing filter slot wearing the
      // style's preset (Showcase's soft clean grade).
      // No grade named: the standing empty settings,
      // the picture exactly as filmed.
      filter: style?.grade == null
          ? const FilterSettings()
          : FilterSettings(preset: style!.grade!),
      // The kit's default track (wave 84), or no music
      // at all — the plain AudioSettings — when no kit
      // (or no track) stands.
      audio: brandAudio,
    );
    final args = FfmpegCommandBuilder().build(
      project: project,
      outputPath: exportPath,
      title: titleOverlay,
      captionStrip: captionStrip,
      // The kit's logo (wave 84), or none.
      logo: brandLogo,
      // The style's zoom and title card (wave 86), or
      // neither — every older render's arguments stay
      // exactly as they were.
      zoom: clipZoom,
      // The Follow-Face crop (wave 91), when a path
      // stood for this clip — one crop at the head of
      // the segment chain; null (Auto, Full frame, a
      // fallback, a baked split) keeps the arguments
      // exactly as they were.
      followCrop: followCrop,
      titleCard: titleCard,
      // The fact card (wave 88), when the sheet's
      // toggle stood and a card could stand — one
      // extra input, or nothing at all.
      factCard: factCardOverlay,
    );
    onProgress(0.58, 'Making the clip…');
    final result = await runner.run(
      args,
      outputPath: exportPath,
      totalDuration: renderMoment.length,
      onProgress: (made) => onProgress(0.58 + 0.4 * made, 'Making the clip…'),
    );
    if (!result.success) {
      throw DirectClipException(result.errorMessage);
    }
    // ---- the End Card itself (wave 89) ------------
    // The export stands in the scratch; the closing
    // card is drawn, held as a short segment, and
    // joined onto its end — the finished file at the
    // clip's own path is then longer by exactly the
    // card's length, and the probe below reads that
    // truth for the result. A card step that fails
    // fails the clip with ffmpeg's own words: a clip
    // promised a card must not silently ship without
    // one (the fact card strip's honesty rule).
    if (endCardStands) {
      onProgress(0.99, 'Adding the end card…');
      await _appendEndCard(
        mainPath: exportPath,
        outputPath: outputPath,
        channelName: endCardChannel,
        logoPath: endCardLogoStands ? endCardLogoPath : null,
        accentArgb: accentArgb,
        work: work,
      );
      if (token.isCancelled) throw const DirectClipCancelled();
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
    // The clip's captions as an .srt file's text
    // (wave 91): the SAME cues the caption strip was
    // drawn from, pinned to the moment's length the
    // same way the strip pins them (linesForDuration
    // over the render moment), spelled by the
    // standing SRT writer (models/captions.dart). The
    // cues were grouped from the render moment's
    // segments, whose timings already travelled
    // through the tighten and teaser maps — so the
    // file speaks the finished clip's own timeline,
    // never the uncut source's. No words heard: the
    // writer answers empty, the field stays null,
    // and the sheet explains plainly instead of
    // saving an empty file.
    final srtText = buildSrt(
      captionSettings.linesForDuration(
        renderMoment.length.inMilliseconds / 1000,
      ),
    );
    return MadeClip(
      filePath: outputPath,
      title: title,
      duration: info.duration,
      width: info.width,
      height: info.height,
      hasAudio: info.hasAudio,
      faceLayout: faceLayout,
      faceCheckFailed: faceCheckFailed,
      followFramed: followCrop != null,
      captionsSrt: srtText.isEmpty ? null : srtText,
    );
  }

  // Follow Face (wave 91): samples [moment] in
  // [sourcePath] for a face to follow — a small frame
  // about twice a second across the moment (the
  // standing grab, asked at the face reading's own
  // 480 cap), the main face's centre read from each
  // through the standing face reader — and builds
  // the smoothed crop path from the readings
  // (engine/face_track.dart). [moment] speaks the
  // timeline of [sourcePath] as the render received
  // it: the plain source's own time, or the
  // tightened/teased file's remapped time — the path
  // is built in THAT timeline, which is the timeline
  // the export's crop reads.
  //
  // Answers the builder's crop when a path stands.
  // No face in any frame, or no pan room in the
  // frame: crop null, readerFailed false — the
  // standing framing decides, Auto's outcome. A
  // reader (or grab) FAILURE mid-sampling: crop
  // null, readerFailed true, and the broken latch
  // set — the reader is not trusted again in this
  // batch, the standing reading's own rule.
  Future<({ClipFollowCrop? crop, bool readerFailed})> _followCropFor({
    required String sourcePath,
    required ClipMoment moment,
    required int sourceWidth,
    required int sourceHeight,
    required DirectClipToken token,
  }) async {
    // No pan room (a squarish source): no path can
    // stand, and no sampling is spent learning so.
    if (followCropSize(sourceWidth, sourceHeight) == null) {
      return (crop: null, readerFailed: false);
    }
    // The readings, one per sampled frame.
    final samples = <FaceTrackSample>[];
    final step = followSampleStepFor(moment.length);
    for (
      var offset = Duration.zero;
      offset < moment.length;
      offset += step
    ) {
      if (token.isCancelled) throw const DirectClipCancelled();
      // This sample's frame, grabbed small like the
      // standing reading's (the model only ever needs
      // a small frame) and deleted once read.
      String? framePath;
      try {
        framePath = await grabFrame(
          videoPath: sourcePath,
          at: moment.start + offset,
          maxLongSide: 480,
        );
        final face = await faceFinder.findFace(imagePath: framePath);
        samples.add(
          FaceTrackSample(
            at: offset,
            // The face's centre as a fraction of the
            // frame's width; null when no face stood.
            centreX: face == null ? null : face.x + face.w / 2,
          ),
        );
      } catch (_) {
        // ANY failure — the grab or the reader —
        // ends the sampling: the reader is latched
        // broken (it is not asked again this batch)
        // and the caller falls back to the standing
        // framing with the failure standing on the
        // clip, never a half-built path.
        _faceReaderBroken = true;
        return (crop: null, readerFailed: true);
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
    // The path itself: null when no face stood in
    // any sampled frame (the honest fallback).
    final path = buildFollowCropPath(
      samples: samples,
      sourceWidth: sourceWidth,
      sourceHeight: sourceHeight,
      span: moment.length,
    );
    if (path == null) return (crop: null, readerFailed: false);
    // The path spelled as the builder's crop: its
    // keyframes in fractional seconds and pixels.
    return (
      crop: ClipFollowCrop(
        width: path.cropWidth,
        height: path.cropHeight,
        y: path.cropY,
        keys: [
          for (final key in path.keys)
            (
              atSeconds: key.at.inMicroseconds / Duration.microsecondsPerSecond,
              x: key.x,
            ),
        ],
      ),
      readerFailed: false,
    );
  }

  // The Hook Teaser (wave 89): cuts [moment]'s peak
  // span out of [sourcePath] and places it in front
  // of the whole window in a new file in [work], and
  // answers that file plus the moment REMAPPED onto
  // it — its start at zero, its length grown by the
  // teaser, its peak and every heard word shifted by
  // the teaser length (engine/clip_teaser.dart) — so
  // the render that follows treats the teaser file
  // exactly the way it treats any source, and every
  // timing it builds speaks teaser time. Null when
  // the moment holds no honest teaser span (barely
  // longer than the teaser itself): the render then
  // proceeds unteased, the honest answer for a
  // moment with nothing to tease with.
  Future<({String filePath, ClipMoment moment, Duration teaserLength})?>
  _teaserMoment({
    required String sourcePath,
    required ClipMoment moment,
    required Directory work,
    required DirectClipToken token,
  }) async {
    // The teaser's span: the peak's neighbourhood,
    // in window-local time (the span's home ground).
    final span = teaserSpanFor(
      momentLength: moment.length,
      peakLocal: moment.peakAt - moment.start,
    );
    if (span == null) return null;
    // Whether the source carries sound decides the
    // cut graph's shape (the tightener's own probe
    // habit: a concat with an audio leg needs an
    // audio stream to exist; a probe that cannot
    // answer leaves the standing assumption — the
    // analysis heard this source's loudness, so it
    // HAS sound).
    var hasAudio = true;
    try {
      hasAudio = (await probe.probe(sourcePath)).hasAudio;
    } catch (_) {
      // The assumption stands (see above).
    }
    // The cut itself: teaser span, then the whole
    // window, joined into one continuous file in the
    // render's scratch.
    final teaserPath = '${work.path}/teaser.mp4';
    final cutResult = await runner.run(
      teaserCutArgs(
        sourcePath: sourcePath,
        windowStart: moment.start,
        teaser: span,
        windowLength: moment.length,
        hasAudio: hasAudio,
        outputPath: teaserPath,
      ),
      outputPath: teaserPath,
      totalDuration: moment.length + span.length,
    );
    if (!cutResult.success) {
      throw DirectClipException(cutResult.errorMessage);
    }
    if (token.isCancelled) throw const DirectClipCancelled();
    // The moment, re-based onto the teaser file (see
    // the header): its words and peak ride the shift.
    return (
      filePath: teaserPath,
      moment: teaserRemapMoment(moment, teaserLength: span.length),
      teaserLength: span.length,
    );
  }

  // Cut the Pauses (wave 87): hears [moment]'s long
  // silences, cuts them out of the window into a new
  // file in [work], and answers that file plus the
  // moment REMAPPED onto it — its start at zero, its
  // length the tightened length, its peak and every
  // heard word moved through the cut map (engine/
  // clip_tightener.dart), so the render that follows
  // treats the tightened file exactly the way it
  // treats any source and the caption strip is built
  // from the remapped timings, never the originals.
  // Null when the moment holds no pause long enough
  // to cut: the render then proceeds untightened, the
  // honest answer for a moment with no dead air. A
  // moment that is ALL pause refuses in plain words —
  // there would be nothing left to make a clip from.
  Future<({String filePath, ClipMoment moment})?> _tightenMoment({
    required String sourcePath,
    required ClipMoment moment,
    required Directory work,
    required DirectClipToken token,
  }) async {
    // Hear the window's silences. A listener that
    // cannot answer fails the clip with its own words:
    // silently rendering untightened under a toggle
    // that promises tightened would be a lie.
    final List<SilenceSpan> heard;
    try {
      heard = await silenceFinder.findSilences(
        sourcePath: sourcePath,
        windowStart: moment.start,
        windowLength: moment.length,
      );
    } catch (e) {
      throw DirectClipException(
        'The pauses in this moment could not be heard: $e',
      );
    }
    if (token.isCancelled) throw const DirectClipCancelled();
    // The cut map: the heard pauses normalised, the
    // spans that survive, and the effective removals
    // the remap must use (the pauses plus any speech
    // slivers the cut folds away — see the tightener).
    final removed = normaliseRemovedSpans(heard, windowLength: moment.length);
    if (removed.isEmpty) return null;
    final kept = keptSpans(windowLength: moment.length, removed: removed);
    if (kept.isEmpty) {
      throw const DirectClipException(
        'This moment is all pause — once the pauses '
        'are cut, nothing is left to make a clip from.',
      );
    }
    final effective = effectiveRemovedSpans(
      windowLength: moment.length,
      removed: removed,
    );
    final newLength = tightenedLength(
      windowLength: moment.length,
      removed: removed,
    );
    // Whether the source carries sound decides the cut
    // graph's shape (a concat with an audio leg needs
    // an audio stream to exist). The probe answers; a
    // probe that cannot answer leaves the standing
    // assumption — moments are picked from loudness, so
    // the source the analysis heard HAS sound.
    var hasAudio = true;
    try {
      hasAudio = (await probe.probe(sourcePath)).hasAudio;
    } catch (_) {
      // The assumption stands (see above).
    }
    // The cut itself: the kept spans joined into one
    // continuous file, in the render's scratch.
    final tightenedPath = '${work.path}/tightened.mp4';
    final cutResult = await runner.run(
      tightenCutArgs(
        sourcePath: sourcePath,
        windowStart: moment.start,
        kept: kept,
        hasAudio: hasAudio,
        outputPath: tightenedPath,
      ),
      outputPath: tightenedPath,
      totalDuration: newLength,
    );
    if (!cutResult.success) {
      throw DirectClipException(cutResult.errorMessage);
    }
    if (token.isCancelled) throw const DirectClipCancelled();
    // The moment, re-based onto the tightened file:
    // its segments first shifted into window-local
    // time (the map's home ground), then remapped
    // through it; its peak remapped the same way.
    final localSegments = [
      for (final segment in moment.segments) segment.shifted(-moment.start),
    ];
    final remappedMoment = ClipMoment(
      start: Duration.zero,
      end: newLength,
      peakAt: remapTime(moment.peakAt - moment.start, effective),
      peakDb: moment.peakDb,
      louderDb: moment.louderDb,
      score: moment.score,
      segments: remapSegments(localSegments, removed: effective),
      title: moment.title,
    );
    return (filePath: tightenedPath, moment: remappedMoment);
  }

  // The Fact card (wave 88): builds the animated fact
  // card for this render — the fact pool from the
  // facts in hand, its window on the clip the viewer
  // sees, its frames drawn by the title renderer and
  // composited into ONE band-sized animated strip by
  // the caption strip's own encode (see
  // engine/fact_card.dart for the pool, the window
  // rules and the animation states). Answers the
  // builder's overlay value, or null when no card
  // stands: fewer than two known facts, or a window
  // the clip cannot hold (see the abstract render's
  // note for why neither is an error).
  Future<FactCardOverlay?> _factCardOverlay({
    // The downloaded file itself: the frame size on
    // the card is read from ITS probe, the ground
    // truth of the file on the phone.
    required String sourcePath,
    // The size the render was handed, standing in
    // when the probe cannot answer.
    required int sourceWidth,
    required int sourceHeight,
    required Duration sourceDuration,
    required String? sourceTitle,
    required String? sourceAuthor,
    required int? sourceViewCount,
    // The moment as the caller named it — NOT the
    // tightened remap: the card's "moment at" fact
    // names the moment's place in the SOURCE video,
    // which is a fact about the source and does not
    // move when the pauses are cut.
    required ClipMoment moment,
    // The length of the clip the viewer will see
    // (the tightened length when tightened): the
    // window is computed in THIS timeline.
    required double clipSeconds,
    // The style's timing shapes: a five-second hook
    // title the card must wait out, and whether a
    // title card opens the clip (the fact card then
    // starts only after it has left).
    required bool hookTitle,
    required bool styleHasTitleCard,
    // The framing this render settled on, and where
    // its captions stand: the card's place is chosen
    // clear of both (see the placement below).
    required bool faceLayout,
    required double captionsTopFraction,
    // The caption band's FOOT on the finished frame
    // (wave 90), when the caller measured one — the
    // centred place on the full frame, whose band
    // stands lower than the standing place's: the
    // card then starts below the band instead of at
    // its standing place. Null = no centred band (or
    // an unmeasurable one): the standing place rules.
    required double? captionsFootFraction,
    // The accent in force (the kit's, the style's, or
    // null for the standing yellow): the card's rule
    // wears it, like every other accent piece.
    required int? accentArgb,
    required Directory work,
    // The Hook Teaser's length in seconds (wave 89):
    // the card's window shifts by it (the window is
    // measured over the moment, not over the teaser
    // in front of it). Zero when no teaser stands.
    required double teaserSeconds,
  }) async {
    // The frame size, from the downloaded file's own
    // probe. A probe that cannot answer leaves the
    // handed-in size standing — both describe the
    // same file, and a card must never fail a render
    // over a fact it can still state honestly.
    var factWidth = sourceWidth;
    var factHeight = sourceHeight;
    try {
      final info = await probe.probe(sourcePath);
      if (info.width > 0 && info.height > 0) {
        factWidth = info.width;
        factHeight = info.height;
      }
    } catch (_) {
      // The handed-in size stands (see above).
    }
    // The pool: only facts with values (engine/
    // fact_card.dart) — and under two of them, no
    // card stands at all.
    final data = buildFactCardData(
      title: sourceTitle,
      author: sourceAuthor,
      viewCount: sourceViewCount,
      sourceDuration: sourceDuration,
      sourceWidth: factWidth,
      sourceHeight: factHeight,
      momentStart: moment.start,
    );
    if (!data.canRender) return null;
    // The window: the card's start pushed past a
    // title card's end (the style's card stands for
    // titleCardSeconds) and past a hook title's five
    // seconds, and shifted by the Hook Teaser's
    // length (wave 89 — the card stands over the
    // moment, never over the teaser); null when the
    // clip cannot hold a card.
    final window = factCardWindow(
      clipSeconds: clipSeconds,
      hookTitle: hookTitle,
      titleCardEndSeconds: styleHasTitleCard ? titleCardSeconds : 0,
      extraStartSeconds: teaserSeconds,
    );
    if (window == null) return null;
    final lifeSeconds = window.end - window.start;
    final lifeMs = (lifeSeconds * 1000).round();

    // The frames: one per tick of the strip's rate,
    // each drawn at its own instant of the card's
    // life by the title renderer. The frame count is
    // the life at ten frames a second, rounded up —
    // the last frame takes the life's remainder.
    final frameCount = (lifeSeconds * captionStripFps).ceil().clamp(1, 1 << 30);
    final framePaths = <String>[];
    for (var k = 0; k < frameCount; k++) {
      final state = factCardFrameAt(
        data,
        k / captionStripFps,
        lifeSeconds: lifeSeconds,
        width: layoutOutWidth,
      );
      final framePath = await titleRenderer.renderFactCardFrame(
        data: data,
        state: state,
        width: layoutOutWidth,
        outputPath: '${work.path}/fact_frame_$k.png',
        accentArgb: accentArgb,
      );
      framePaths.add(framePath);
    }

    // The strip's band: the card's own height at the
    // export width (the metrics the drawing used).
    final bandHeight = FactCardMetrics(layoutOutWidth)
        .bandHeight(
          rowCount: data.rows.length,
          hasTitle: data.titleLine != null,
        )
        .round();

    // The strip's segments: each frame for its tick,
    // the last for the life's remainder (the strip
    // encode's own shape — see captionStripArgs).
    final tickMs = 1000 ~/ captionStripFps;
    final segments = <(String, int)>[
      for (var k = 0; k < frameCount; k++)
        (
          framePaths[k],
          k < frameCount - 1 ? tickMs : lifeMs - tickMs * (frameCount - 1),
        ),
    ];

    // The encode: one pass, the frames composited at
    // the band's own size and rate — the strip
    // encode's argument list, read whole.
    final stripPath = '${work.path}/fact_card.apng';
    final result = await runner.run(
      captionStripArgs(
        segments: segments,
        width: layoutOutWidth,
        height: bandHeight,
        outputPath: stripPath,
      ),
      outputPath: stripPath,
      totalDuration: Duration(milliseconds: lifeMs),
    );
    if (!result.success) {
      // The card could not be drawn together: name
      // it with ffmpeg's own words, the caption
      // strip's honesty rule — a clip promised a
      // card must not silently ship without one.
      throw DirectClipException(result.errorMessage);
    }

    // The card's place: the lower-middle of the
    // frame, where the showcase samples' cards rest
    // — clear of the title at the top and of the
    // caption band under it. On the face path the
    // captions stand under the seam, so the card
    // starts below them instead; either way its foot
    // is pinned inside the frame.
    var topFraction = 0.56;
    if (faceLayout) {
      // The captions' foot: their top plus the band a
      // large caption line stands in, and a breath.
      final belowCaptions = captionsTopFraction + 0.185;
      if (belowCaptions > topFraction) topFraction = belowCaptions;
    } else if (captionsFootFraction != null) {
      // The centred band's foot (wave 90), measured
      // by the caller from the strip itself, and a
      // breath: the card starts below the band it
      // would otherwise stand on.
      final belowCaptions = captionsFootFraction + 0.03;
      if (belowCaptions > topFraction) topFraction = belowCaptions;
    }
    final bandFraction = bandHeight / layoutOutHeight;
    if (topFraction + bandFraction > 0.97) {
      topFraction = 0.97 - bandFraction;
    }
    return FactCardOverlay(
      filePath: stripPath,
      startSeconds: window.start,
      seconds: lifeSeconds,
      topFraction: topFraction,
    );
  }

  // The End Card (wave 89): appends the closing card
  // to the finished export at [mainPath] and writes
  // the joined file to [outputPath]. The card PNG is
  // drawn by the title renderer (the channel's name
  // and the kit's logo — the creator's own branding),
  // held as a short video segment of exactly
  // [endCardSeconds], then joined to the export by
  // one concat that normalises both halves to the
  // same rate, format and sound rate first — so the
  // finished file plays as one continuous clip,
  // longer by the card's length. Any step's failure
  // is the clip's failure, in ffmpeg's own words
  // (see the caller's note).
  Future<void> _appendEndCard({
    required String mainPath,
    required String outputPath,
    required String channelName,
    required String? logoPath,
    required int? accentArgb,
    required Directory work,
  }) async {
    // Whether the export carries sound decides the
    // segment's and the concat's shape (the
    // tightener's probe habit; a probe that cannot
    // answer leaves the standing assumption — a
    // direct clip's export is made from a moment the
    // analysis heard, so it HAS sound).
    var hasAudio = true;
    try {
      hasAudio = (await probe.probe(mainPath)).hasAudio;
    } catch (_) {
      // The assumption stands (see above).
    }
    // The card's picture: the title renderer's
    // end-card hand, at the canvas's own size.
    final cardPng = await titleRenderer.renderEndCard(
      channelName: channelName,
      logoPath: logoPath,
      width: layoutOutWidth,
      height: layoutOutHeight,
      outputPath: '${work.path}/end_card.png',
      accentArgb: accentArgb,
    );
    // The card as a short video segment: the still,
    // held for the card's seconds (with silence
    // under it when the clip carries sound, so the
    // concat's audio leg has something to join).
    final segmentPath = '${work.path}/end_card.mp4';
    final segment = await runner.run(
      endCardSegmentArgs(
        pngPath: cardPng,
        hasAudio: hasAudio,
        outputPath: segmentPath,
      ),
      outputPath: segmentPath,
      totalDuration: Duration(milliseconds: (endCardSeconds * 1000).round()),
    );
    if (!segment.success) {
      throw DirectClipException(segment.errorMessage);
    }
    // The join: the export, then the card, into the
    // finished file at the clip's own path.
    final joined = await runner.run(
      endCardConcatArgs(
        mainPath: mainPath,
        cardPath: segmentPath,
        hasAudio: hasAudio,
        outputPath: outputPath,
      ),
      outputPath: outputPath,
    );
    if (!joined.success) {
      throw DirectClipException(joined.errorMessage);
    }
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
    // The centre choice (wave 90): when it stands,
    // the band is centred on the frame instead of
    // standing at [topFraction] — the top is computed
    // from the measured band height below (see
    // effectiveTopFraction). Placement only: the
    // states, their windows and the encode are the
    // standing ones.
    required bool centreBand,
    // The My Brand accent (wave 84): the lit word's
    // colour, when the kit names one. Null draws the
    // standing accent yellow.
    required int? highlightArgb,
  }) async {
    // Nothing to draw: no captions at all.
    if (!captions.hasCaptions) return null;
    // The lines that will show, in order, windows
    // pinned to the moment.
    final lines = captions.linesForDuration(momentLength.inMilliseconds / 1000);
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

    // The band's place on the finished frame (wave
    // 90): the caller's standing top — or, when the
    // centre choice stands, the top that centres THIS
    // band on the frame: half the frame's height
    // minus half the band's, as a fraction of the
    // frame. The band's height is its tallest state's
    // (measured just above), so the centre is the
    // band's own, not a guess.
    final effectiveTopFraction = centreBand
        ? (((layoutOutHeight - stripHeight) / 2) / layoutOutHeight)
              .clamp(0.0, 1.0)
              .toDouble()
        : topFraction;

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

    // The encode: one pass, the states composited at
    // the strip's own size and rate — each segment a
    // looped input held for its length (see
    // captionStripArgs for why the recipe is the
    // filter, not the demuxer).
    final stripPath = '$workDir/captions.apng';
    final totalMs = segments.fold<int>(0, (sum, s) => sum + s.$2);
    final result = await runner.run(
      captionStripArgs(
        segments: segments,
        width: stripWidth,
        height: stripHeight,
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
      // The place decided above (wave 90): the
      // standing top, or the centred one.
      topFraction: effectiveTopFraction,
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

/// The strip encode's INPUT rate (wave 89): the rate
/// the segment stills are looped at before the concat
/// filter brings the joined stream down to
/// [captionStripFps]. High enough that rounding a
/// hold to its frames costs at most 5 ms (see
/// captionStripArgs for the measurements that set it).
const int stripInputFps = 100;

/// How long a style's opening title card stands (wave
/// 86), in seconds: long enough to read the video's
/// title and its channel, short enough that the clip
/// itself is already moving under it — the showcase
/// edits' own measure. The moment's title takes over
/// at exactly this second (see the render).
const double titleCardSeconds = 2.0;

/// How long the End Card stands (wave 89), in
/// seconds: long enough to read the channel's name
/// and take in the logo, short enough to be a
/// sign-off rather than a second video. The finished
/// clip grows by exactly this much (the toggle's own
/// line in the sheet says so).
const double endCardSeconds = 2.0;

/// The end card segment's argument list (wave 89):
/// the drawn card PNG held as a still for exactly
/// [endCardSeconds] at the tall canvas's rate and
/// format — and, when the clip carries sound, a
/// silent audio leg of the same length (anullsrc at
/// the app's standing 44.1 kHz), so the concat below
/// has two whole halves to join. A fresh encode at
/// the app's standing intermediate quality (the
/// window cut's recipe).
List<String> endCardSegmentArgs({
  required String pngPath,
  required bool hasAudio,
  required String outputPath,
}) {
  // The card's length, in the builder's seconds
  // format.
  final length = FfmpegCommandBuilder.seconds(
    Duration(milliseconds: (endCardSeconds * 1000).round()),
  );
  return [
    // The still, looped for exactly the card's length.
    '-loop', '1',
    '-t', length,
    '-i', pngPath,
    // The silence, of exactly the same length, when
    // sound rides (see the header).
    if (hasAudio) ...[
      '-f',
      'lavfi',
      '-t',
      length,
      '-i',
      'anullsrc=r=44100:cl=stereo',
    ],
    // The segment encode: the canvas's rate and
    // format, the intermediate recipe.
    '-c:v', 'libx264',
    '-preset', 'veryfast',
    '-crf', '18',
    '-pix_fmt', 'yuv420p',
    '-r', '30',
    if (hasAudio) ...['-c:a', 'aac', '-b:a', '160k'],
    outputPath,
  ];
}

/// The end card join's argument list (wave 89): the
/// finished export and the card segment, each
/// normalised to the same frame rate, pixel format,
/// sample aspect and (when sound rides) sample rate,
/// then joined by one concat into the finished file
/// — so the two halves play as one continuous clip
/// whatever rates the source gave the export. A
/// fresh encode at the app's standing intermediate
/// quality (the window cut's recipe), fast-started
/// like every file the app writes.
List<String> endCardConcatArgs({
  required String mainPath,
  required String cardPath,
  required bool hasAudio,
  required String outputPath,
}) {
  // The graph: both pictures normalised alike, both
  // sounds resampled alike, then the concat.
  final graph = StringBuffer()
    ..write('[0:v]setsar=1,fps=30,format=yuv420p[v0];')
    ..write('[1:v]setsar=1,fps=30,format=yuv420p[v1];');
  if (hasAudio) {
    graph
      ..write('[0:a]aresample=44100[a0];')
      ..write('[1:a]aresample=44100[a1];')
      ..write('[v0][a0][v1][a1]concat=n=2:v=1:a=1[outv][outa]');
  } else {
    graph.write('[v0][v1]concat=n=2:v=1:a=0[outv]');
  }
  return [
    '-i', mainPath,
    '-i', cardPath,
    // The join graph (see above).
    '-filter_complex', graph.toString(),
    '-map', '[outv]',
    if (hasAudio) ...['-map', '[outa]'],
    // The finished encode, the intermediate recipe.
    '-c:v', 'libx264', '-preset', 'veryfast', '-crf', '18',
    if (hasAudio) ...['-c:a', 'aac', '-b:a', '160k'],
    // Fast start, like every file the app writes.
    '-movflags', '+faststart',
    outputPath,
  ];
}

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
  final total = reach % tickMs == 0 ? reach : reach + (tickMs - reach % tickMs);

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

/// The strip encode's argument list (wave 83; the
/// recipe corrected in wave 89): each segment's PNG
/// enters as its own looped input, held for exactly
/// its length, the inputs are padded to the strip's
/// [width]x[height] — states are padded UNDER their
/// words with transparency, so a shorter state's
/// letters keep the strip's top — and joined by the
/// concat FILTER at the strip's frame rate, encoded
/// as an animated PNG with its alpha kept whole (the
/// sticker encode's codec, wave 78 — the app's proven
/// alpha carrier).
///
/// Why not the concat DEMUXER (the wave 83 recipe)?
/// Measured on the shipped ffmpeg in wave 89: a list
/// stated as 4 s + 4 s + 6 s landed its boundaries at
/// ≈3.7 s and ≈7.7 s and its stream ran long, so the
/// encode's -t cap cut real content off the tail —
/// and in the export, the strip overlay's shortest=1
/// then cut a captioned clip's VIDEO to the strip's
/// shortened stream (a 14 s clip measured 8.8 s of
/// video).
///
/// The recipe's own rules, also measured in wave 89:
/// the looped inputs run at [stripInputFps] and each
/// hold is rounded to that rate's nearest frame
/// (10 ms), because a looped input can only hold for
/// whole input frames — at the image rate of 25 the
/// rounding stretched every 100 ms fact-card tick to
/// 120 ms (a 2 s strip ran 2.4 s), and a hold under
/// one frame at ANY rate never ends on this ffmpeg
/// (a tightened caption list's 2 ms gap hung the
/// encode outright; rounded to 10 ms it simply
/// becomes part of the state beside it, which at the
/// strip's 10 fps is what would show anyway). At
/// 100 fps the three hard cases measure exact:
/// twenty 100 ms holds give twenty frames, a
/// 1000/2/1000 ms list gives its twenty frames, and
/// 4 s + 4 s + 6 s lands its boundaries at 4.0 and
/// 8.0 with the full 140 frames. The inputs are the
/// strip's own small stills in this one small encode
/// — never the export graph the wave 82 audit
/// measured — so the input count costs nothing the
/// audit cared about.
List<String> captionStripArgs({
  required List<(String, int)> segments,
  required int width,
  required int height,
  required String outputPath,
}) {
  // One looped input per segment, each held for its
  // length rounded to the input rate's frame (see
  // the doc above): at 100 fps a frame is 10 ms, so
  // the rounding costs at most 5 ms a segment — and
  // guarantees no hold is ever under one frame.
  final args = <String>[];
  for (final segment in segments) {
    final frames = (segment.$2 * stripInputFps + 500) ~/ 1000;
    args.addAll([
      '-loop',
      '1',
      '-framerate',
      '$stripInputFps',
      '-t',
      FfmpegCommandBuilder.seconds(
        Duration(
          milliseconds: (frames < 1 ? 1 : frames) * (1000 ~/ stripInputFps),
        ),
      ),
      '-i',
      segment.$1,
    ]);
  }
  // The join: every input normalised (RGBA, padded
  // to the strip's canvas under its words), then the
  // concat filter in order, then the strip's rate.
  final filter = StringBuffer();
  for (var i = 0; i < segments.length; i++) {
    filter.write(
      '[$i:v]format=rgba,pad=$width:$height:0:0:'
      'color=0x00000000[s$i];',
    );
  }
  filter.write([for (var i = 0; i < segments.length; i++) '[s$i]'].join());
  filter.write(
    'concat=n=${segments.length}:v=1:a=0,'
    'fps=$captionStripFps[vout]',
  );
  args.addAll([
    '-filter_complex', filter.toString(),
    '-map', '[vout]',
    // The animated PNG codec, its alpha kept whole.
    '-c:v', 'apng',
    '-pix_fmt', 'rgba',
    outputPath,
  ]);
  return args;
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
