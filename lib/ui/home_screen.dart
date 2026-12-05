// home_screen.dart — the EDITOR screen: a fixed CapCut-style editor
// (rebuilt in Wave A after sal's verdict on v1.1.0: "the scrolling page
// is bohat bekar — everything must be in one line in front of the user";
// shell redesigned in Wave R1 after his verdict on v2.0.x: the look was
// plain and dead — "murdaar").
//
// A naming note for whoever maintains this next: the class is called
// HomeScreen because for the app's first versions this WAS the home
// screen — the app opened straight into the editor. Since the shell
// wave the app opens on the shell's Home TAB (ui/app_shell.dart) and
// this screen is the editor the shell pushes for one project: it
// edits the project its EditorState was built with, auto-saving into
// that project's library slot, and its header carries a back button
// (when the shell hands it an onClose) plus the always-visible
// accent Export button the CapCut checklist asks for (item 70).
//
// The page NEVER scrolls up and down. Top to bottom, always on screen:
//   1. Preview area  — flexible height; plays the SELECTED clip inside a
//                      box letterboxed to the project's canvas shape,
//                      with a big play/pause button, elapsed/total
//                      times and a seek slider. Playback starts at the
//                      clip's trim start and loops inside the trim
//                      window, so what you see is what will export.
//                      With no clips it is an inviting empty state
//                      instead of a dead black box: a soft gradient
//                      panel with a big accent "+" button that starts
//                      the same import flow as the Add Video tool.
//   2. Timeline      — fixed-height horizontal strip of clip cards;
//                      tap a card to select that clip. Once a clip's
//                      still frames are extracted (thumbnail_service)
//                      its card is a filmstrip — real frames side by
//                      side with the used length on a small chip —
//                      until then (or if extraction fails) it is the
//                      plain name + length card.
//   3. Status line   — total length, or the empty-project hint, with
//                      the Undo button at its right end (always
//                      visible, greyed out when there is no history).
//   4. Panel area    — appears only while a tool is open: Trim sliders,
//                      Size choices, the Filters visual preset library
//                      + intensity + adjustment sliders, the Effects
//                      cards, the Speed choices, the Transition cards,
//                      the Text title editor, the Captions manual
//                      caption lines, the Sticker emoji/badge
//                      grids, the Overlay picture-in-picture choices,
//                      the Audio music controls, Quality
//                      choices, or the Export progress/result
//                      (progress bar, the plain-words "Saved to your
//                      Gallery" box, Share button).
//   5. Tool line     — ONE fixed horizontal row of big icon+label
//                      buttons, CapCut style: Add Video, Trim, Split,
//                      Delete, Move Left, Move Right, Size, Filters,
//                      Effects, Speed, Transition, Text, Captions,
//                      Sticker,
//                      Overlay, Audio, Quality, Export.
//                      Trim, Size, Filters, Effects, Speed, Transition,
//                      Text, Captions, Sticker, Overlay, Audio and
//                      Quality open
//                      their panel above the tool line; Split/Delete/
//                      Move act at once. The open tool's icon sits on
//                      an accent pill.
//
// The header (Wave R1, extended by the shell wave): the "Editor"
// wordmark, a back button at the left when the shell pushed this
// editor (it returns to the shell; the project stays saved), and
// two actions on the right — the always-visible accent Export
// button (checklist item 70) and the Settings gear. The version,
// Updates and account all live inside Settings; the v2.0.x header
// squeezed wordmark + version + Updates + Settings + Undo into
// one row and clipped Undo off the edge of narrow phones — Undo
// (and now Redo) live in the status line instead, and Updates
// stayed inside Settings.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
// material_ui also exports an Easing (its animation class);
// the Easing this file names is the motion model's own shelf
// (models/motion_track.dart), so the library's is hidden.
import 'package:material_ui/material_ui.dart' hide Easing;
import 'package:video_player/video_player.dart';

import '../account/account_store.dart';
import '../account/key_value_store.dart';
import '../engine/caption_recognizer.dart';
import '../engine/ffmpeg_command_builder.dart';
import '../engine/ffmpeg_runner.dart';
import '../engine/project_files_check.dart';
import '../engine/filter_preview_service.dart';
import '../engine/frame_save_service.dart';
import '../engine/cutout_service.dart';
import '../engine/scene_service.dart';
import '../engine/direct_clip_service.dart';
import '../engine/direct_clip_session.dart';
import '../models/direct_clip.dart';
import '../models/scene_settings.dart';
import '../engine/layout_service.dart';
import '../engine/media_probe.dart';
import '../engine/animated_sticker_service.dart';
import '../engine/auto_sfx.dart';
import '../engine/moment_finder.dart';
import '../engine/perfect_cuts.dart';
import '../engine/post_image_renderer.dart';
import '../engine/noise_floor.dart';
import '../engine/noise_residual.dart';
import '../engine/scope_service.dart';
import '../engine/sfx_preview.dart';
import '../engine/sfx_service.dart';
import '../engine/silence_finder.dart';
import '../engine/sound_analyser.dart';
import '../engine/thumbnail_service.dart';
import '../engine/title_png.dart';
import '../models/ask_commands.dart';
import '../models/audio_fix.dart';
import '../models/audio_settings.dart';
import '../models/background_settings.dart';
import '../models/captions.dart';
import '../models/clip.dart';
import '../models/clip_effect.dart';
import '../models/cutout_settings.dart';
import '../models/facecam_box.dart';
import '../models/export_preset.dart';
import '../models/export_queue.dart';
import '../models/fix_settings.dart';
import '../models/logo_settings.dart';
import '../models/loud_moment.dart';
import '../models/motion_track.dart';
import '../models/overlay_settings.dart';
import '../models/polish_recipe.dart';
import '../models/post_pack.dart';
import '../models/project.dart';
import '../models/saved_setup.dart';
import '../models/silence_range.dart';
import '../models/sound_levels.dart';
import '../models/placed_sticker.dart';
import '../models/sticker_settings.dart';
import '../models/title_settings.dart';
import '../models/title_style_preset.dart';
import '../models/transition.dart';
import '../models/video_filter.dart';
import '../settings/editor_defaults.dart';
import '../settings/tool_line.dart';
import '../state/editor_state.dart';
import '../storage/brand_store.dart';
import '../storage/export_name.dart';
import '../storage/export_preset_store.dart';
import '../storage/look_file.dart';
import '../storage/looks_store.dart';
import '../storage/lut_store.dart';
import '../storage/my_sounds_store.dart';
import '../storage/my_stickers_store.dart';
import '../storage/media_saver.dart';
import '../storage/project_library.dart';
import '../storage/setups_store.dart';
import 'background_row.dart';
import 'brand_widgets.dart';
import 'animated_sticker_sheet.dart';
import 'ask_sheet.dart';
import 'cutout_sheet.dart';
import 'scene_sheet.dart';
import 'direct_clips_sheet.dart';
import 'auto_sfx_sheet.dart';
import 'perfect_cuts_sheet.dart';
import 'post_generator_sheet.dart';
import 'sfx_library_sheet.dart';
import 'my_sticker_tile.dart';
import 'project_takes_screen.dart';
import 'settings_screen.dart';
import 'app_theme.dart';
import 'design_widgets.dart';

// Formats a Duration for labels, e.g. 65.2 seconds -> "1:05.2".
String formatDuration(Duration d) {
  // Total length in fractional seconds.
  final totalSeconds = d.inMilliseconds / 1000;
  // Whole minutes contained in the duration.
  final minutes = totalSeconds ~/ 60;
  // Seconds left after removing the whole minutes.
  final seconds = totalSeconds - minutes * 60;
  // Long values read as m:ss.s; short ones as plain seconds.
  if (minutes > 0) {
    return '$minutes:${seconds.toStringAsFixed(1).padLeft(4, '0')}';
  }
  return '${seconds.toStringAsFixed(1)}s';
}

// Formats a Duration as a clock position, e.g. 3.2 seconds ->
// "0:03.2" — the Cut Silences list's row shape, where a position
// inside the clip always shows its minutes, even when they are 0
// (formatDuration drops them for short values, which reads fine
// for lengths but not for positions in a list).
String formatClock(Duration d) {
  // Total length in fractional seconds.
  final totalSeconds = d.inMilliseconds / 1000;
  // Whole minutes contained in the duration.
  final minutes = totalSeconds ~/ 60;
  // Seconds left after removing the whole minutes.
  final seconds = totalSeconds - minutes * 60;
  return '$minutes:${seconds.toStringAsFixed(1).padLeft(4, '0')}';
}

// The Voice Fix presets the Audio panel offers as chips, in
// order: each is a name plus the exact AudioFix it fills in. The
// numbers live on the presets themselves (models/audio_fix.dart)
// and the panel's own controls show them once filled in — a chip
// is a starting point the user can read, never a hidden mode.
const _voiceFixPresets = <(String, AudioFix)>[
  ('Off', AudioFix.off),
  ('Voice', AudioFix.voice),
  ('Voice Memo', AudioFix.voiceMemo),
  ('Master −1 dB', AudioFix.master),
];

// Which tool panel is open above the tool line (none when null is used).
enum _ToolPanel {
  trim,
  size,
  filters,
  effects,
  speed,
  transition,
  text,
  captions,
  sticker,
  overlay,
  audio,
  quality,
  export
}

// The answer an overlay file pick hands back: the picked
// file's path, its display name, and whether it is a photo
// (a still image) rather than a video — the export loops a
// photo for its whole window, while a video plays. The
// Overlay panel's pick goes through a seam returning this
// (see HomeScreen.overlayPicker), so a widget test can drive
// the panel's add/remove flow without the platform picker.
typedef OverlayPick = ({String path, String name, bool isImage});

// The answer a music-video pick hands back: the picked video
// file's path and its display name. The Audio panel's "Use
// sound from a video" pick goes through a seam returning this
// (see HomeScreen.musicVideoPicker), so a widget test can
// drive the flow without the platform picker — the
// OverlayPick seam, mirrored. Whether the video HAS sound is
// not part of the pick: the flow probes for that itself (see
// _pickMusicVideo), the way the Add Video flow probes its
// picks before they reach the timeline.
typedef MusicVideoPick = ({String path, String name});

// The answer a replace-clip video pick hands back: the picked
// video file's path and its display name. The Trim panel's
// "Replace this clip's video…" pick goes through a seam
// returning this (see HomeScreen.replaceClipPicker), so a
// widget test can drive the flow without the platform
// picker — the MusicVideoPick seam, mirrored. The new file's
// facts are not part of the pick: the flow probes for them
// itself (see _replaceClipVideo), the way the Add Video flow
// probes its picks before they reach the timeline.
typedef ReplaceClipPick = ({String path, String name});

// The file extensions the Overlay pick reads as PHOTOS rather
// than videos, matched against the picked file's extension.
const _imageExtensions = {
  'jpg',
  'jpeg',
  'png',
  'gif',
  'webp',
  'bmp',
  'heic',
  'heif',
};

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.state,
    this.keyValueStore,
    this.thumbnailService,
    this.filterPreviewService,
    this.frameSaveService,
    this.layoutService,
    this.cutoutService,
    this.cutoutImagePicker,
    this.sceneService,
    this.directClipService,
    this.directClipSessionStore,
    this.scopeService,
    this.lutStore,
    this.runner,
    this.silenceFinder,
    this.momentFinder,
    this.captionRecognizer,
    this.noiseFloorMeasurer,
    this.noiseResidualService,
    this.soundAnalyser,
    this.mediaProbe,
    this.autoSaveSwitch,
    this.onAccentChanged,
    this.onClose,
    this.projectName,
    this.projectId,
    this.overlayPicker,
    this.musicVideoPicker,
    this.replaceClipPicker,
    this.lookShareService,
    this.lookFilePicker,
    this.myStickersStore,
    this.stickerImagePicker,
    this.fileExists,
    this.sfxService,
    this.animatedStickerService,
    this.postImageRenderer,
    this.mySoundsStore,
    this.sfxSoundPicker,
    this.sfxPreviewPlayerFactory,
    this.initialAskIntent,
  });

  // Optional ready-made editor state. The app's start-up passes one
  // (built from the user's saved defaults); widget tests pass one
  // with clips already on the timeline so they can exercise the
  // panels without file picking. Null = a fresh state is created.
  final EditorState? state;

  // Optional string store behind the Settings screen's accounts and
  // defaults. The app passes the real SharedPreferences-backed one;
  // tests pass an in-memory fake. Null = a real one is created.
  final KeyValueStore? keyValueStore;

  // Optional thumbnail extractor for the timeline filmstrips. The
  // app uses the platform default; widget tests pass a fake that
  // hands back canned frames (or none), so no test ever spawns a
  // real extraction. Null = the platform default is created.
  final ThumbnailService? thumbnailService;

  // Optional filter-preview renderer for the Filters panel's visual
  // preset grid. The app uses the platform default (built over the
  // thumbnail service above); widget tests pass a fake that hands
  // back a canned picture (or none), so no test ever spawns a real
  // render. Null = the platform default is created.
  final FilterPreviewService? filterPreviewService;

  // Optional frame renderer for the Filters panel's "Save this
  // frame as a photo" button (wave 58): renders the selected
  // clip's current frame — canvas-fitted and graded with the
  // project's look — as one JPEG for the Gallery. The app uses
  // the real renderer over the screen's own runner; widget
  // tests pass a fake that records the ask and writes dummy
  // bytes, so the render → Gallery flow can be exercised
  // without a real render. Null = the real renderer is created.
  final FrameSaveService? frameSaveService;

  // Optional Layout baker for the Trim panel's Layout section
  // (wave 67): bakes the selected clip's whole source file
  // into the tall facecam-over-gameplay layout. The app uses
  // the real baker over the screen's own runner and probe;
  // widget tests pass a fake that records the ask and writes
  // dummy bytes, so the setup → bake → swap flow can be
  // exercised without a real bake. Null = the real baker is
  // created.
  final ClipLayoutService? layoutService;

  // Optional Person Cutout baker for the Trim panel's
  // Cutout section (wave 73): cuts the person out of the
  // selected clip's used window over a new background and
  // lands the result as a NEW clip after it. The app uses
  // the real baker over the screen's own runner and probe
  // (with the platform person segmenter); widget tests pass
  // a fake that records the ask and writes dummy bytes, so
  // the setup → bake → new-clip flow can be exercised
  // without a real bake. Null = the real baker is created.
  final PersonCutoutService? cutoutService;

  // Optional background-photo picker for the Cutout sheet's
  // image background (wave 73): answers the picked photo's
  // path, or null when the user cancelled. The app uses the
  // system image picker; tests hand in a canned answer.
  // Null = the system picker is used.
  final Future<String?> Function()? cutoutImagePicker;

  // Optional 3D Photo Scene baker for the Trim panel's
  // Scene section (wave 79): turns the selected clip's
  // frame at its used window's start into a cinematic
  // moving scene (camera moves over the frame, with the
  // cutout's person layer travelling ahead of the scene
  // when one is found) and lands the result as a NEW
  // clip after it. The app uses the real baker over the
  // screen's own runner and probe (with the platform
  // person segmenter); widget tests pass a fake that
  // records the ask and writes dummy bytes, so the
  // setup → bake → new-clip flow can be exercised
  // without a real bake. Null = the real baker is created.
  final PhotoSceneService? sceneService;

  // Optional Direct Clips service for the Trim panel's
  // Make Clips section (wave 80): analyses the selected
  // clip's whole source video (loudness + speech), lists
  // its strongest moments and renders the ticked ones as
  // 9:16 clips, landed as NEW clips after the selected
  // one. The app uses the real service over the screen's
  // own runner, probe, loudness measurer and caption
  // recogniser; widget tests pass a fake that answers
  // canned moments and writes dummy bytes, so the
  // find → tick → make → new-clip flow can be exercised
  // without a real render. Null = the real service is
  // created.
  final DirectClipService? directClipService;

  // Optional Direct Clips session store (wave 82): the
  // Make Clips sheet's on-disk memory. Null = the real
  // app-files store is created.
  final DirectClipSessionStore? directClipSessionStore;

  // Optional scope renderer for the Filters panel's Scopes section
  // (wave 22). The app uses the platform default (built over the
  // thumbnail service above); widget tests pass a fake that hands
  // back a canned scope picture (or none), so no test ever spawns
  // a real render. Null = the platform default is created.
  final ScopeService? scopeService;

  // Optional LUT importer for the Filters panel's "Add LUT" tile:
  // copies a picked .cube file into the app's own storage and
  // answers the stored path. The app uses the real importer;
  // widget tests pass a fake that answers a canned path, so no
  // test ever touches the platform storage channel. Null = the
  // real importer is created.
  final LutStore? lutStore;

  // Optional export engine for the Export flow. The app uses the
  // platform default; widget tests pass a fake that "renders" by
  // writing dummy bytes, so the export result state (Share and
  // Post to TikTok buttons included) can be exercised end to end
  // without a real render. Null = the platform default is created.
  final FfmpegRunner? runner;

  // Optional silence listener for the Audio panel's Cut Silences
  // section. The app uses the platform default; widget tests pass
  // a fake that hands back canned ranges, so the find → confirm →
  // cut flow can be exercised without listening to a real file.
  // Null = the platform default is created.
  final SilenceFinder? silenceFinder;

  // Optional loudness measurer for the Audio panel's Loud
  // moments section (wave 64). The app uses the platform
  // default; widget tests pass a fake that hands back a canned
  // per-second loudness series, so the find → list → trim flow
  // can be exercised without listening to a real file. Null =
  // the platform default is created.
  final MomentFinder? momentFinder;

  // Optional speech listener for the Captions panel's Auto
  // captions sheet (wave 68). The app uses the platform
  // default (built over the screen's own runner); widget
  // tests pass a fake that hands back canned segments, so the
  // sheet → listen → store flow can be exercised without a
  // phone's recogniser. Null = the platform default is
  // created.
  final CaptionRecognizer? captionRecognizer;

  // Optional noise measurer for the Audio panel's Noise Fix
  // section (step 1: measure the clip's noise floor). The app
  // uses the platform default; widget tests pass a fake that
  // hands back a canned floor, so the measure → store flow can
  // be exercised without listening to a real file. Null = the
  // platform default is created.
  final NoiseFloorMeasurer? noiseFloorMeasurer;

  // Optional removed-noise renderer for the Noise Fix section's
  // "Hear what's removed" button. The app uses the platform
  // default; widget tests pass a fake that answers a canned file
  // path, so the render → share flow can be exercised without a
  // real render. Null = the platform default is created.
  final NoiseResidualService? noiseResidualService;

  // Optional sound measurer for the Quality panel's sound check.
  // The app uses the platform default; widget tests pass a fake
  // that hands back canned levels, so the check → lines flow can
  // be exercised without measuring a real render. Null = the
  // platform default is created.
  final SoundAnalyser? soundAnalyser;

  // Optional media prober for the facts the flows read before
  // they store a pick (the Add Video flow's duration/size/audio
  // facts, and the music-video flow's has-sound check, wave 54).
  // The app leaves this null and the platform default is
  // created; widget tests pass a fake that answers canned
  // facts, so the flows run without ffprobe or ffmpeg-kit —
  // the runner seam, mirrored.
  final MediaProbe? mediaProbe;

  // Optional LIVE auto-save switch (see settings/editor_defaults):
  // the app's start-up creates it from the saved choice and wires
  // the project save through it; Settings flips it. Null = no live
  // wiring (tests) — the persisted choice still applies next start.
  final AutoSaveSwitch? autoSaveSwitch;

  // Optional accent-change callback: Settings calls it with the
  // new seed colour (ARGB) so the app root can rebuild its theme
  // at once. Null = picks are only persisted (tests).
  final void Function(int argb)? onAccentChanged;

  // Optional close action: the shell hands one in, and the header
  // then shows a back button at its left that calls it (returning
  // to the shell — the project stays saved in its library slot).
  // Null = no back button: the editor is the root screen, as it
  // was before the shell existed (and as standalone tests pump it).
  final VoidCallback? onClose;

  // Optional library name of the project being edited: the shell
  // hands it in so an export preset's {project} file-name token
  // can speak the project's real name. Null = the editor stands
  // alone (tests, the pre-shell root) and the token falls back
  // to "My Project", the library's own default name.
  final String? projectName;

  // Optional library id of the project being edited: the shell
  // hands it in so the header's Takes button (wave 48) can open
  // this project's takes — the takes live in the library, under
  // this id, beside the project's own slot. Null = the editor
  // stands alone (tests, the pre-shell root): there is no
  // library slot to keep takes for, so the button is not shown.
  final String? projectId;

  // Optional overlay file picker for the Overlay panel's "Add
  // overlay video or photo": answers the picked file (or null
  // when the user cancels). The app leaves this null and the
  // panel uses the platform file picker; widget tests pass a
  // fake that answers a canned pick, so the panel's add/remove
  // flow can be exercised without the platform picker — the
  // seam the injected stores and services set the pattern for.
  final Future<OverlayPick?> Function()? overlayPicker;

  // Optional video picker for the Audio panel's "Use sound
  // from a video": answers the picked video file (or null when
  // the user cancels). The app leaves this null and the panel
  // uses the platform file picker; widget tests pass a fake
  // that answers a canned pick, so the pick → probe → store
  // flow can be exercised without the platform picker — the
  // overlayPicker seam, mirrored.
  final Future<MusicVideoPick?> Function()? musicVideoPicker;

  // Optional video picker for the Trim panel's "Replace this
  // clip's video…": answers the picked video file (or null
  // when the user cancels). The app leaves this null and the
  // panel uses the platform file picker; widget tests pass a
  // fake that answers a canned pick, so the pick → probe →
  // swap flow can be exercised without the platform picker —
  // the musicVideoPicker seam, mirrored.
  final Future<ReplaceClipPick?> Function()? replaceClipPicker;

  // Optional look-file bridge for the My Looks shelf's share /
  // bring-in flows (wave 35): writes a saved look out as a small
  // ".editorlook.json" file and reads a picked one back in. The
  // app leaves this null and the real cache-folder service is
  // created; widget tests pass a fake, so the flows run without
  // the platform storage channel.
  final LookShareService? lookShareService;

  // Optional look-file picker for the My Looks shelf's "Bring in
  // a look": answers the picked file's path (or null when the
  // user cancels). The app leaves this null and the shelf uses
  // the platform file picker; widget tests pass a fake that
  // answers a canned path — the overlayPicker seam, mirrored.
  final Future<String?> Function()? lookFilePicker;

  // Optional My Stickers shelf for the Sticker panel (wave 39):
  // imports the user's own photos into the app's storage and
  // keeps the shelf's path list. The app leaves this null and
  // the real app-storage shelf is created over the screen's
  // string store; widget tests pass a fake, so the shelf's
  // add/choose/delete flow runs without the platform storage
  // channel — the lutStore seam, mirrored.
  final MyStickersStore? myStickersStore;

  // Optional sticker-photo picker for the shelf's "Add a sticker
  // photo": answers the picked photo (or null when the user
  // cancels). The app leaves this null and the shelf uses the
  // platform file picker; widget tests pass a fake that answers
  // a canned pick — the overlayPicker seam, mirrored.
  final Future<StickerImagePick?> Function()? stickerImagePicker;

  // Optional existence test for the open-time missing-files
  // check (wave 44): answers whether a file is on the phone.
  // The app leaves this null and the check reads the disk
  // itself (engine/project_files_check.dart's diskFileExists);
  // widget tests pass a fake that answers from a set of
  // surviving paths, so the notice can be exercised without
  // real files — the overlayPicker seam, mirrored.
  final bool Function(String path)? fileExists;

  // Optional sound-effects service for the Audio panel's
  // Sound effects library (wave 70): renders the built-in
  // effects and makes the copies placements keep. The app
  // uses the real service over the screen's own runner;
  // widget tests pass a fake that records the asks and writes
  // dummy files, so the browse → add flow runs without a real
  // render — the layoutService seam, mirrored. Null = the
  // real service is created.
  final SfxService? sfxService;

  // Optional animated-sticker service for the Sticker
  // panel's Animated Stickers studio (wave 78): renders a
  // sticker spec into its animated file and makes the
  // copies placements keep. The app uses the real service
  // over the screen's own runner; widget tests pass a fake
  // that records the asks and writes dummy files, so the
  // compose → place flow runs without a real render — the
  // sfxService seam, mirrored. Null = the real service is
  // created.
  final AnimatedStickerService? animatedStickerService;

  // Optional card renderer for the Export panel's Post
  // Generator (wave 74): draws the post pack's picture
  // card from the project's frame and title. The app uses
  // the real dart:ui renderer; widget tests pass a fake
  // that records the asks and answers a stand-in file, so
  // the generate → save flow runs without a real draw —
  // the frameSaveService seam, mirrored. Null = the real
  // renderer is created.
  final PostImageRenderer? postImageRenderer;

  // Optional My Sounds shelf for the same library (wave 70):
  // the user's own audio files, copied into the app's
  // storage. The app leaves this null and the real shelf is
  // created over the screen's string store; widget tests pass
  // a fake, so the add / remove flow runs without the
  // platform storage channel — the myStickersStore seam,
  // mirrored.
  final MySoundsStore? mySoundsStore;

  // Optional audio picker for the library's "Add your own
  // sound": answers the picked file (or null when the user
  // cancels). The app leaves this null and the library uses
  // the platform file picker; widget tests pass a fake that
  // answers a canned pick — the overlayPicker seam, mirrored.
  final Future<SfxFilePick?> Function()? sfxSoundPicker;

  // Optional preview-player factory for the library's play
  // buttons (wave 70): the sheet makes one player for its own
  // lifetime. The app leaves this null and the sheet makes
  // the real player; widget tests pass a factory handing back
  // a fake that only records the asks, so no test ever makes
  // a sound.
  final SfxPreviewPlayer Function()? sfxPreviewPlayerFactory;

  // Optional Ask command to run as this editor opens
  // (wave 77): chosen in the Home shell's Ask panel,
  // which opened this project for it. The editor runs
  // it once, after its first frame, through the same
  // dispatch its own Ask panel uses (see
  // _dispatchAskIntent). Null = the editor opens
  // plainly, as it always has.
  final AskIntent? initialAskIntent;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

// The outcome of ONE main-export render + Gallery save (see
// _HomeScreenState._renderMainExport): the shared core the
// single Export button and the export queue's run both drive,
// so each caller phrases the result its own way — the single
// export in its result-box sentences, the queue in per-job
// rows and a summary count. Three shapes: the render failed
// (no file), the file was made but the Gallery save failed
// (the file still exists and is remembered for Share), or the
// file was saved.
class _MainExportOutcome {
  // True when the render produced a file at all.
  final bool rendered;

  // True when the file also landed in the Gallery.
  final bool saved;

  // The real error text of the step that failed (ffmpeg's own
  // words for a failed render, the saver's reason for a failed
  // save). Null when the export saved.
  final String? error;

  // The rendered file's temp path, when one was made — the
  // Share / Post to TikTok buttons' file (also kept on the
  // screen's _lastExportPath by the core itself).
  final String? outputPath;

  // True when the project's sticker was one of the user's own
  // photos whose file is no longer on the phone: the video was
  // made WITHOUT the sticker, and the callers name the gap in
  // their result line (stickerImageMissingVideoMessage — the
  // missing-part rule). Always false for a failed render (no
  // video was made at all, with or without anything).
  final bool stickerImageMissing;

  // How many placed ANIMATED stickers (wave 78) were left
  // out of this render because their rendered files are no
  // longer on the phone: the video was made WITHOUT them,
  // and the callers name the gap in their result line
  // (animatedStickerMissingMessage — the missing-part
  // rule, the photo sticker's rule restated for a list).
  // Zero for a failed render (no video was made at all).
  final int animatedStickersMissing;

  const _MainExportOutcome._({
    required this.rendered,
    required this.saved,
    this.error,
    this.outputPath,
    this.stickerImageMissing = false,
    this.animatedStickersMissing = 0,
  });

  // The render (or building its command) failed: no file.
  factory _MainExportOutcome.renderFailed(String error) =>
      _MainExportOutcome._(rendered: false, saved: false, error: error);

  // The file was made but could not be delivered to the
  // Gallery: it still exists for sharing.
  factory _MainExportOutcome.saveFailed(
    String outputPath,
    String error, {
    bool stickerImageMissing = false,
    int animatedStickersMissing = 0,
  }) =>
      _MainExportOutcome._(
        rendered: true,
        saved: false,
        error: error,
        outputPath: outputPath,
        stickerImageMissing: stickerImageMissing,
        animatedStickersMissing: animatedStickersMissing,
      );

  // The file was made and saved to the Gallery.
  factory _MainExportOutcome.savedOk(
    String outputPath, {
    bool stickerImageMissing = false,
    int animatedStickersMissing = 0,
  }) =>
      _MainExportOutcome._(
        rendered: true,
        saved: true,
        outputPath: outputPath,
        stickerImageMissing: stickerImageMissing,
        animatedStickersMissing: animatedStickersMissing,
      );
}

class _HomeScreenState extends State<HomeScreen> {
  // The single source of editing truth for this screen. Uses the state
  // handed in by the app (or a test) when there is one, otherwise a
  // fresh one.
  late final EditorState _state = widget.state ?? EditorState();

  // The string store behind the Settings screen's accounts and
  // defaults: the one handed in by the app (or a test's fake) when
  // there is one, otherwise the real SharedPreferences-backed store.
  late final KeyValueStore _kv =
      widget.keyValueStore ?? SharedPreferencesKeyValueStore();

  // Local accounts (sign up / sign in) over that store, for Settings.
  late final AccountStore _accountStore = AccountStore(_kv);

  // The user's standing new-project choices over that store, also
  // for Settings (the start-up read of the same store lives in main).
  late final DefaultsStore _defaultsStore = DefaultsStore(_kv);

  // The user's tool-line arrangement over the same store (wave
  // 41): the editor reads the layout for its bottom line, and
  // Settings (opened from this screen's gear) writes it through
  // its own store over the same strings.
  late final ToolLineStore _toolLineStore = ToolLineStore(_kv);

  // The tool-line arrangement as loaded: which tools stand in
  // the bottom line, in the user's order. Starts at the default
  // (every tool, in the app's order — the row exactly as it has
  // always stood); the load in initState replaces it with the
  // saved one, and the line re-reads it when the user comes
  // back from Settings (see the gear's onPressed).
  ToolLineLayout _toolLine = ToolLineLayout.defaults;

  // The project library over that same store, for the Settings
  // Storage section (the saved projects' count + total size) and
  // for Download my data (the projects summary).
  late final ProjectLibrary _projectLibrary = ProjectLibrary(_kv);

  // True when this screen created (and therefore must dispose) _state.
  late final bool _ownsState = widget.state == null;

  // Engine pieces (interfaces — platform picks the implementation).
  // The media prober: the one handed in (tests) when there is one,
  // otherwise the platform default.
  late final MediaProbe _probe = widget.mediaProbe ?? createDefaultProbe();
  // The export engine: the one handed in (tests) when there is one,
  // otherwise the platform default.
  late final FfmpegRunner _runner = widget.runner ?? createDefaultRunner();
  final FfmpegCommandBuilder _builder = FfmpegCommandBuilder();

  // Existence test for the open-time missing-files check (wave
  // 44): the one handed in (tests) when there is one, otherwise
  // the real disk read from the checker's own file.
  late final bool Function(String path) _fileExists =
      widget.fileExists ?? diskFileExists;

  // Timeline filmstrip extractor: the one handed in (tests) when
  // there is one, otherwise the platform default (Wave R1).
  late final ThumbnailService _thumbnails =
      widget.thumbnailService ?? createDefaultThumbnailService();

  // Filter-preview renderer for the Filters panel's visual grid:
  // the one handed in (tests) when there is one, otherwise the
  // platform default built over the thumbnail service above (the
  // previews grade that service's frames).
  late final FilterPreviewService _filterPreviews =
      widget.filterPreviewService ??
          createDefaultFilterPreviewService(_thumbnails);

  // Frame renderer for the Filters panel's "Save this frame
  // as a photo" button (wave 58): the one handed in (tests)
  // when there is one, otherwise the real renderer over the
  // screen's own runner — the export's runner, so one screen
  // never runs two engines.
  late final FrameSaveService _frameSaver =
      widget.frameSaveService ?? FfmpegFrameSaveService(runner: _runner);

  // Layout baker for the Trim panel's Layout section (wave
  // 67): the one handed in (tests) when there is one,
  // otherwise the real baker over the screen's own runner
  // and probe — the export's engine pieces, so one screen
  // never runs two engines.
  late final ClipLayoutService _layoutService = widget.layoutService ??
      AppClipLayoutService(runner: _runner, probe: _probe);

  // Person Cutout baker for the Trim panel's Cutout section
  // (wave 73): the one handed in (tests) when there is one,
  // otherwise the platform default over the screen's own
  // runner and probe — the export's engine pieces again,
  // with the platform person segmenter behind it.
  late final PersonCutoutService _cutoutService =
      widget.cutoutService ??
          createDefaultCutoutService(runner: _runner, probe: _probe);

  // 3D Photo Scene baker for the Trim panel's Scene
  // section (wave 79): the one handed in (tests) when
  // there is one, otherwise the platform default over
  // the screen's own runner and probe — the cutout's
  // engine pieces again, with the platform person
  // segmenter behind its probe.
  late final PhotoSceneService _sceneService = widget.sceneService ??
      createDefaultSceneService(runner: _runner, probe: _probe);

  // Direct Clips service for the Trim panel's Make Clips
  // section (wave 80): the one handed in (tests) when
  // there is one, otherwise the platform default over
  // the screen's own runner, probe, loudness measurer,
  // caption recogniser and layout baker — the screen's
  // engine pieces again, so one screen never runs two
  // engines.
  late final DirectClipService _directClipService =
      widget.directClipService ??
          createDefaultDirectClipService(
            runner: _runner,
            probe: _probe,
            momentFinder: _momentFinder,
            recognizer: _captionRecognizer,
            layoutService: _layoutService,
          );

  // The Make Clips sheet's session store (wave 82): the
  // one handed in, or the real app-files store.
  late final DirectClipSessionStore _directClipSessionStore =
      widget.directClipSessionStore ??
          createDefaultDirectClipSessionStore();

  // Scope renderer for the Filters panel's Scopes section: the one
  // handed in (tests) when there is one, otherwise the platform
  // default built over the thumbnail service above (the scopes
  // measure that service's frames, graded).
  late final ScopeService _scopes =
      widget.scopeService ?? createDefaultScopeService(_thumbnails);

  // LUT importer for the Filters panel's "Add LUT" tile: the one
  // handed in (tests) when there is one, otherwise the real
  // importer into the app's own storage.
  late final LutStore _lutStore = widget.lutStore ?? AppLutStore();

  // The My Looks shelf (the user's own saved grades) over the
  // same string store as the accounts and defaults — the photo
  // editor reads and writes the SAME shelf, so a look saved over
  // a photo is waiting here too, and the other way round.
  late final LooksStore _looksStore = LooksStore(_kv);

  // The My Setups shelf (the user's own saved look-and-sound
  // setups, wave 51) over the same string store — shared
  // across every project by design: a setup saved here is
  // offered here for whichever project is open, which is the
  // whole point of saving one.
  late final SetupsStore _setupsStore = SetupsStore(_kv);

  // The look-file bridge for the shelf's share / bring-in flows:
  // the one handed in (tests) when there is one, otherwise the
  // real cache-folder service.
  late final LookShareService _lookShare =
      widget.lookShareService ?? AppLookShareService();

  // The My Stickers shelf (the user's own photos as stickers,
  // wave 39) over the same string store — the photo editor
  // reads and writes the SAME shelf, so a sticker photo added
  // over a photo is waiting here too, and the other way round.
  late final MyStickersStore _myStickersStore =
      widget.myStickersStore ?? AppMyStickersStore(_kv);

  // Sound-effects service for the Audio panel's Sound
  // effects library (wave 70): the one handed in (tests) when
  // there is one, otherwise the real service over this
  // screen's own runner — the export's engine, so one screen
  // never runs two engines.
  late final SfxService _sfxService =
      widget.sfxService ?? createDefaultSfxService(runner: _runner);

  // Animated-sticker service for the Sticker panel's
  // Animated Stickers studio (wave 78): the one handed in
  // (tests) when there is one, otherwise the real service
  // over this screen's own runner — the export's engine,
  // so one screen never runs two engines.
  late final AnimatedStickerService _animatedStickerService =
      widget.animatedStickerService ??
      createDefaultAnimatedStickerService(runner: _runner);

  // Card renderer for the Export panel's Post Generator
  // (wave 74): the one handed in (tests) when there is one,
  // otherwise the real dart:ui renderer — it draws through
  // the engine's own canvas, not the runner, so there is
  // nothing to share with the export's engine here.
  late final PostImageRenderer _postImageRenderer =
      widget.postImageRenderer ?? DartUiPostImageRenderer();

  // The My Sounds shelf (the user's own sounds, wave 70) over
  // the same string store — shared across every project by
  // design: a sound shelved here is offered here for whichever
  // project is open, like the My Stickers shelf.
  late final MySoundsStore _mySoundsStore =
      widget.mySoundsStore ?? AppMySoundsStore(_kv);

  // The user's own export presets (wave 27) over the same
  // string store — the Export panel's Presets row reads and
  // writes this shelf; the three built-in presets are data in
  // the model and never touch it.
  late final ExportPresetStore _exportPresetStore =
      ExportPresetStore(_kv);

  // The My Brand kit (the user's own colours, logo and title
  // style) over the same string store — the photo editor and
  // the shell read the SAME kit, so a colour saved anywhere is
  // offered everywhere the kit surfaces.
  late final BrandStore _brandStore = BrandStore(_kv);

  // The kit as loaded for the panels (the Text panel's brand
  // chips, the Size panel's background swatches, the Sticker
  // panel's My logo section). Starts empty; the load in
  // initState fills it, and the panels simply show no brand
  // pieces until it lands (or forever, on an empty kit).
  BrandKit _brandKit = BrandKit.empty;

  // Silence listener for the Audio panel's Cut Silences section:
  // the one handed in (tests) when there is one, otherwise the
  // platform default.
  late final SilenceFinder _silenceFinder =
      widget.silenceFinder ?? createDefaultSilenceFinder();

  // Loudness measurer for the Audio panel's Loud moments
  // section: the one handed in (tests) when there is one,
  // otherwise the platform default.
  late final MomentFinder _momentFinder =
      widget.momentFinder ?? createDefaultMomentFinder();

  // Speech listener for the Captions panel's Auto captions
  // sheet (wave 68): the one handed in (tests) when there is
  // one, otherwise the platform default over this screen's
  // own runner (the chunk extractions are engine work like
  // any other).
  late final CaptionRecognizer _captionRecognizer =
      widget.captionRecognizer ??
          createDefaultCaptionRecognizer(runner: _runner);

  // Noise measurer for the Audio panel's Noise Fix section: the
  // one handed in (tests) when there is one, otherwise the
  // platform default.
  late final NoiseFloorMeasurer _noiseFloorMeasurer =
      widget.noiseFloorMeasurer ?? createDefaultNoiseFloorMeasurer();

  // Removed-noise renderer for the Noise Fix section's preview
  // button: the one handed in (tests) when there is one,
  // otherwise the platform default.
  late final NoiseResidualService _noiseResidualService =
      widget.noiseResidualService ?? createDefaultNoiseResidualService();

  // Sound measurer for the Quality panel's sound check: the one
  // handed in (tests) when there is one, otherwise the platform
  // default.
  late final SoundAnalyser _soundAnalyser =
      widget.soundAnalyser ?? createDefaultSoundAnalyser();

  // Gallery saver / share bridge: after an export, this puts the video
  // where the user can actually find it (the Gallery) and shares it.
  final MediaSaver _mediaSaver = MediaSaver();

  // Title drawer: at export time this renders the project's title
  // text into the PNG the command builder overlays on the video.
  final TitlePngRenderer _titleRenderer = TitlePngRenderer();

  // Preview player for the selected clip (null until a clip is selected).
  VideoPlayerController? _player;

  // The clip the current player was built for, and the trim window it
  // must stay inside (start at trimStart, loop back at trimEnd). The
  // window is in SOURCE time (that is what a player's position means);
  // _playerSpeed is the speed the player runs at inside that window, so
  // the time it takes to cross the window is the clip's used duration.
  // _playerSourcePath is the file the player was built over: a
  // Replace (wave 57) keeps the clip's id but swaps its file, and
  // the player must be rebuilt over the new file, not keep playing
  // the old one under the same id.
  String? _playerClipId;
  String? _playerSourcePath;
  Duration _playerTrimStart = Duration.zero;
  Duration _playerTrimEnd = Duration.zero;
  double _playerSpeed = 1.0;

  // (The player's listener is the _onPlayerTick method below; its
  // tear-off is passed to add/removeListener so the exact same
  // callback can be detached when the player is replaced.)

  // The open-time missing-files notice (wave 44): the one
  // sentence naming the files this project uses that could not
  // be found when the editor opened, or '' when there is
  // nothing to say — everything was found, or the user has
  // dismissed it with "Got it". Set once per open by
  // _checkOpenFilesOnce; the check itself never touches the
  // project (a missing part is named, never swapped or
  // removed).
  String _missingFilesNotice = '';

  // True once the open-time missing-files check has run for
  // this open. The brand kit is re-read whenever a panel opens
  // or the kit changes, and the check rides its first landing
  // (it needs the kit's logo path) — this flag keeps it to
  // exactly one run per open, however often the kit is re-read
  // afterwards.
  bool _openFilesChecked = false;

  // The first-video guidance (wave 46): whether the project
  // open here is the user's ONLY library project, and whether
  // the guided first run is already over (a first export has
  // happened — the persisted 'guided.done' flag). Both are
  // read once per open by _loadGuideState; while both say the
  // run is live, the status area carries one gentle step line
  // (see _guideLine). A second project existing, or the flag,
  // ends the guidance for good — there is no dismissal state
  // to go stale, because both conditions only ever move one
  // way (libraries grow; a first export stays done).
  bool _guideOnlyProject = false;
  bool _guidedDone = false;

  // Import / export progress state.
  bool _importing = false;
  bool _exporting = false;
  double _exportProgress = 0;
  String _exportMessage = '';
  bool _exportFailed = false;

  // Internal temp path of the last successful export — kept ONLY so
  // the "Share video" and "Post to TikTok" buttons can hand the file
  // to the share sheet / the TikTok app.
  // It is never displayed: users get plain words, not raw paths.
  String? _lastExportPath;

  // Internal temp path of the last main export's .srt captions
  // sidecar, written when that export carried captions (see
  // _export) — kept ONLY so the "Share captions (.srt)" button can
  // hand the file to the share sheet. Null whenever the last
  // export had no captions (or none has run), which is exactly
  // when the button hides.
  // It is never displayed either: users get plain words.
  String? _lastExportSrtPath;

  // The Export panel's File name field (wave 69): the name the
  // next main export will be saved under, WITHOUT the ".mp4"
  // the field shows as its suffix. The controller is seeded
  // when this editor opens (see _seedExportNameField): with
  // the project's remembered name when it has one, else with
  // the name the app would use right now (the selected
  // preset's pattern name, or the dated default).
  final TextEditingController _exportNameController =
      TextEditingController();

  // True when the field holds a name the USER chose — typed in
  // this session, or remembered on the project from an earlier
  // one. While false, the field merely DISPLAYS the app's
  // default (refreshed when a preset is picked and when an
  // export starts), and exports are named exactly as they
  // always were; the moment the user types, the field's words
  // become the name (cleaned and uniquified at export time —
  // see _mainExportDisplayName).
  bool _exportNameTouched = false;

  // The stored export name the field was last seeded or
  // synced with. _syncWithState compares the project's stored
  // name against this: a difference means the name changed
  // somewhere other than this field (a Takes restore, an
  // undo, a project swap), and the field follows it. The
  // field's own typing updates this in step (through
  // EditorState.setExportName, which stores the same words),
  // so typing never fights the sync.
  String _exportNameSeed = '';

  // Which tool panel is open above the tool line (null = none open).
  _ToolPanel? _openPanel;

  // Timeline drag-to-reorder (Wave 24): the index of the clip card
  // being long-press-dragged along the strip, and the index of the
  // slot the pointer is currently over (the slot the clip would
  // land in on drop). Both null while no drag is running. These
  // live ONLY here in the screen — the reorder itself is committed
  // once, on drop, through EditorState.moveClip, so a whole drag
  // costs exactly one undo step however many slots it crosses.
  int? _dragFromIndex;
  int? _dragHoverIndex;

  // Local trim slider positions (seconds). Sliders move these freely;
  // the state is only updated when the user lifts their finger
  // (onChangeEnd), so one drag = one undo step, not fifty.
  double _trimStartSec = 0;
  double _trimEndSec = 0;
  String? _trimClipId;

  // Local Split point slider position (seconds into the selected
  // clip's used part), with the same drag habit as trim: it moves
  // freely while dragging and lands in the state on onChangeEnd
  // (EditorState.setSplitOffset — which may SNAP it onto a nearby
  // marker; _syncWithState then mirrors the snapped value back,
  // so the thumb is seen to jump onto the marker). _splitDragging
  // tells _syncWithState not to overwrite the local value mid-drag.
  // Between drags it mirrors the state's split point for the
  // selected clip (the middle until the user sets one).
  double _splitPointSec = 0;
  bool _splitDragging = false;

  // Local Overlay window slider positions (seconds), with the
  // same drag habit as trim: they move freely while dragging and
  // land in the state on onChangeEnd (one undo step per drag).
  // _ovlDragging tells _syncWithState not to overwrite them from
  // the state mid-drag; between drags they mirror the project's
  // stored overlay window (the length mirrors the REMAINING
  // timeline while the stored length is "to the end").
  double _ovlStartSec = 0;
  double _ovlLengthSec = 1;
  bool _ovlDragging = false;

  // The Overlay panel's chroma strength slider position
  // (0–100), with the same drag habit as the window sliders
  // above: it moves freely while dragging (under the same
  // _ovlDragging flag) and lands in the state on onChangeEnd,
  // one undo step per drag. Between drags it mirrors the
  // project's stored strength.
  double _ovlChromaStrength =
      OverlaySettings.chromaStrengthDefault.toDouble();

  // The Overlay panel's Free place slider positions, as
  // PERCENTS of the frame (5–95, the model's pinned range in
  // the panel's own units), with the same drag habit as the
  // sliders above: they move freely while dragging (under the
  // same _ovlDragging flag) and land in the state together on
  // onChangeEnd, one undo step per drag. Between drags they
  // mirror the overlay's EFFECTIVE centre — the free place
  // while one is stored, the named spot's centre otherwise —
  // so the sliders always start where the overlay sits.
  double _ovlFreeX = 88;
  double _ovlFreeY = 88;

  // Local filter slider positions, with the same drag habit as trim:
  // they move freely while dragging and land in the state on
  // onChangeEnd (one undo step per drag). _filterDragging tells
  // _syncWithState not to overwrite them from the state mid-drag.
  // _fltIntensity is the preset strength as a percentage (0–100,
  // the way the panel shows it; the state stores 0.0–1.0).
  double _fltBrightness = 0;
  // The Fix section's Denoise slider position (the fix's dose,
  // 0–100), with the same drag habit as the look sliders below.
  double _fltDenoise = 0;
  double _fltContrast = 1;
  double _fltSaturation = 1;
  double _fltHighlights = 0;
  double _fltShadows = 0;
  double _fltSharpen = 0;
  double _fltWarmth = 0;
  double _fltTint = 0;
  double _fltIntensity = 100;
  // The Character dose as a percentage (0–100, the way the panel
  // shows it; the state stores 0.0–1.0), with the same drag habit.
  double _fltCharacter = 0;
  // The Levels trio's slider positions (whole numbers -100..100,
  // the way the state stores them), with the same drag habit.
  double _fltBlackPoint = 0;
  double _fltMidtones = 0;
  double _fltWhitePoint = 0;
  bool _filterDragging = false;

  // Which scope the Filters panel's Scopes section is showing.
  // Pure panel state: a scope only MEASURES the picture, so the
  // choice never reaches the project or the export.
  ScopeKind _scopeKind = ScopeKind.histogram;

  // The My Looks shelf as last loaded from the store (newest
  // first), shown as tiles under the Filters panel's preset grid.
  // Loaded when the screen starts and refreshed whenever the
  // Filters panel opens or the shelf changes (save / delete), so
  // the tiles never pose as a fresher shelf than they are.
  List<SavedLook> _myLooks = [];

  // The My Looks section's last plain-words outcome: set when an
  // applied look's LUT file was gone (the rest of the look was
  // applied and the gap is named here), and by the share /
  // bring-in flows (wave 35: a look saved from a file, a LUT that
  // stayed behind, a file refused, a share that failed), cleared
  // by the next clean apply or save. Shown under the tiles.
  String _lookMessage = '';

  // The My Setups shelf as last loaded from the store (newest
  // first), shown as rows under the Filters panel's My Looks
  // section. Loaded when the screen starts and refreshed
  // whenever the shelf changes (save / rename / delete), so
  // the rows never pose as a fresher shelf than they are.
  List<SavedSetup> _mySetups = [];

  // The My Setups section's last plain-words outcome: set
  // when an applied setup named a gap it could not carry (a
  // LUT, a sticker photo — see SavedSetup.gapNote), and when
  // a save found the shelf full. Shown under the rows.
  String _setupMessage = '';

  // The Polish section's result line (wave 50): what the last
  // polish added, in the recipe's own words, set when a polish
  // lands and shown under the Polish button. Empty until the
  // first polish of this session.
  String _polishMessage = '';

  // The My Stickers shelf as last loaded from the store (the
  // stored copies' paths, newest first), shown as thumbnails in
  // the Sticker panel. Loaded when the screen starts and
  // refreshed whenever the shelf changes (add / delete), so the
  // thumbnails never pose as a fresher shelf than they are.
  List<String> _myStickers = [];

  // The My Stickers section's last plain-words outcome: set when
  // an add's copy could not be made (the real reason), cleared
  // by the next clean add. Shown under the thumbnails.
  String _myStickerMessage = '';

  // The Text panel's text field controller. The field is the source
  // while the panel is open (typing writes through to the state on
  // every change); the controller is (re)loaded from the state's
  // title each time the panel opens, so Undo changes made elsewhere
  // are picked up then — never mid-typing.
  final TextEditingController _titleController = TextEditingController();

  // Local music volume slider position (0.0–1.0), with the same drag
  // habit as the trim and filter sliders: it moves freely while
  // dragging and lands in the state on onChangeEnd (one undo step per
  // drag). _audioDragging tells _syncWithState not to overwrite it
  // from the state mid-drag.
  double _audioVolume = 0.5;
  bool _audioDragging = false;

  // The envelope point being composed in the Audio panel: a time
  // (seconds into the video) and a level (0.0–1.0). These are pure
  // panel-local composing values — nothing reaches the project
  // until the user taps "Add point", so no drag flags or state
  // mirroring are needed for them.
  double _envTime = 0;
  double _envLevel = 0.5;

  // The Cut Silences scan's working state (Audio panel): whether a
  // scan is running, the ranges the last scan found, the clip +
  // trim window those ranges belong to (a scan answers for ONE
  // exact window — re-trimming the clip retires its list, so a
  // stale list can never be cut into a changed clip), which listed
  // rows are ticked for cutting, and the section's last outcome
  // line ("No silences found…", "Cut 3 silences · …").
  bool _findingSilences = false;
  List<SilenceRange>? _foundSilences;
  String _foundSilencesKey = '';
  Set<int> _tickedSilences = {};
  String _silenceMessage = '';

  // The Perfect Cuts outcome line (Audio panel, wave 75):
  // what the last landed apply did, in plain words — "Cut
  // 3 suggested cuts" with its too-small tail when any
  // were skipped. The review itself lives in its sheet
  // (ui/perfect_cuts_sheet.dart); this line is the
  // section's standing record of it, the silence scan's
  // message habit. '' until an apply lands.
  String _perfectCutsMessage = '';

  // The Auto SFX outcome line (Audio panel, wave 76):
  // what the last landed placement did, in plain words —
  // "Placed 6 sounds" with its could-not-be-made tail
  // when any ticked sound failed. The review itself
  // lives in its sheet (ui/auto_sfx_sheet.dart); this
  // line is the section's standing record of it. ''
  // until a placement lands.
  String _autoSfxMessage = '';

  // The Loud moments scan's working state (Audio panel, wave
  // 64): whether a scan is running, the moments the last scan
  // found, the clip + trim window those moments belong to (the
  // silence scan's staleness habit — re-trimming the clip or
  // switching clips retires the list, so a stale moment can
  // never be trimmed into a changed clip), and the section's
  // last outcome line ("No loud moments found in this clip.",
  // "Trim set to the loud moment.").
  bool _findingMoments = false;
  List<LoudMoment>? _foundMoments;
  String _foundMomentsKey = '';
  String _momentMessage = '';

  // The Replace flow's outcome line (Trim panel, wave 57):
  // what the last swap did, in plain words — "Clip replaced.",
  // or the pulled-in line when the new video was shorter than
  // the kept window. '' until a swap lands; a fresh pick
  // clears it, so a stale outcome never stands under a new
  // attempt (the silence scan's message habit).
  String _replaceMessage = '';

  // The Save-frame flow's state (Filters panel, wave 58):
  // [_savingFrame] disables the button while a render +
  // Gallery save runs; [_frameSaveMessage] is its outcome
  // line — "Saved to Pictures." or the failure's real reason
  // — '' until a save lands. Saving a frame is NOT an edit:
  // nothing here ever touches the editor state.
  bool _savingFrame = false;
  String _frameSaveMessage = '';

  // The Layout flow's state (Trim panel, wave 67):
  // [_layoutBusy] disables the section's button while a bake
  // runs; [_layoutMessage] is its outcome line under the
  // button — the made line, or the refusal/failure's plain
  // words — '' until a bake lands; a fresh open of the setup
  // sheet clears it, so a stale outcome never stands under a
  // new attempt (the Replace habit above).
  bool _layoutBusy = false;
  String _layoutMessage = '';

  // The Person Cutout flow's state (Trim panel, wave 73):
  // [_cutoutBusy] disables the section's button while a
  // bake runs (the sheet carries the live progress and the
  // Cancel; the flag is the panel's own guard, the Layout
  // habit); [_cutoutMessage] is its outcome line under the
  // button — the made line from the bake's own frame
  // counts, the cancelled line, or the refusal/failure's
  // plain words — '' until a bake lands; a fresh open of
  // the sheet clears it, like the Layout message above.
  bool _cutoutBusy = false;
  String _cutoutMessage = '';

  // The 3D Photo Scene flow's state (Trim panel, wave
  // 79): [_sceneBusy] disables the section's button while
  // a bake runs (the sheet carries the live progress and
  // the Cancel; the flag is the panel's own guard, the
  // Cutout habit); [_sceneMessage] is its outcome line
  // under the button — the made line, the cancelled line,
  // or the refusal/failure's plain words — '' until a
  // bake lands; a fresh open of the sheet clears it, like
  // the Cutout message above.
  bool _sceneBusy = false;
  String _sceneMessage = '';

  // The Direct Clips flow's state (Trim panel, wave
  // 80): [_directClipsBusy] disables the section's
  // button while the sheet is open (the sheet carries
  // the analysis, the list and the render progress;
  // the flag is the panel's own guard, the Scene
  // habit); [_directClipsMessage] is its outcome line
  // under the button — the added line, or the closed-
  // without-adding line — '' until a sheet visit lands;
  // a fresh open of the sheet clears it, like the
  // Scene message above.
  bool _directClipsBusy = false;
  String _directClipsMessage = '';

  // Local Voice Fix slider positions (Audio panel), with the same
  // drag habit as the filter sliders: they move freely while
  // dragging and land in the state on onChangeEnd (one undo step
  // per drag). _fixDragging tells _syncWithState not to overwrite
  // them from the state mid-drag; between drags they mirror the
  // SELECTED clip's stored fix, so switching clips or undoing
  // shows that clip's own numbers.
  double _fixGateDb = -35;
  double _fixRatio = 3;
  double _fixEqLow = 0;
  double _fixEqMid = 0;
  double _fixEqHigh = 0;
  bool _fixDragging = false;

  // Local Effect Amount slider position (Effects panel), with
  // the same drag habit as the Voice Fix sliders: it moves
  // freely while dragging and lands in the state on onChangeEnd
  // (one undo step per drag). _fxDragging tells _syncWithState
  // not to overwrite it from the state mid-drag; between drags
  // it mirrors the SELECTED clip's stored amount, so switching
  // clips or undoing shows that clip's own number.
  double _fxAmount = 100;
  bool _fxDragging = false;

  // The Noise Fix section's working state (Audio panel): the
  // Amount slider's local position (the same drag habit as the
  // Voice Fix sliders above — it mirrors the SELECTED clip's
  // stored dose between drags and lands on onChangeEnd), whether
  // a measurement or a removed-noise render is running, and the
  // section's last outcome line. The measured floor itself is
  // NOT panel state: it lives on the clip's fix, so it survives
  // the panel closing and rides the project save.
  double _fixNoiseAmount = 0;
  bool _measuringNoise = false;
  bool _renderingRemovedNoise = false;
  String _noiseMessage = '';

  // The sound check's working state (Quality panel): whether a
  // check is running, the levels the last check measured (null =
  // never checked, or the project changed since — a stale answer
  // must never pose as a fresh one), and the last plain-words
  // outcome when a check could not run.
  bool _measuring = false;
  SoundLevels? _measuredLevels;
  String _measureMessage = '';

  // The project object the last sound check measured (identity,
  // not value: every committed edit replaces the Project object,
  // so a different object here means the sound may have changed
  // and the measured levels are retired — see _syncWithState).
  Project? _measuredProject;

  // The export preset shelf as loaded for the Export panel
  // (the user's own presets, newest first; the built-ins are
  // added from the model when the row is built). Starts empty;
  // the load in initState fills it.
  List<ExportPreset> _userPresets = [];

  // The export preset currently selected in the Export panel,
  // or null for "no preset" — the state every render starts in,
  // whose commands are byte-identical to the ones the app has
  // always built. While a preset is selected, the panel's
  // renders (main export + the shelf) apply its deltas at build
  // time only; the project itself is never changed (the model
  // file tells the whole story).
  ExportPreset? _selectedPreset;

  // The id of the preset the last sound check measured WITH
  // (null = it measured the plain project). A check measures
  // the preset-applied graph while a preset is selected, so a
  // later selection change retires its levels exactly like a
  // project change does — see _syncWithState and _togglePreset.
  String? _measuredPresetId;

  // The EXPORT QUEUE (wave 36): the jobs lined up in the
  // Export panel, in run order. Session state only — the
  // queue is a plan for the next few minutes, never written
  // into the project (the model file tells why).
  final ExportQueue _exportQueue = ExportQueue();

  // The errors of the jobs still standing in the queue, by job
  // id: the real error the job's last run spoke, printed in
  // its row until it succeeds or is removed. A job that has
  // never run (or whose retry is under way) has no entry.
  final Map<String, String> _queueJobErrors = {};

  // True while a queue run works through its jobs. The panel's
  // buttons mostly sleep on _exporting already; this flag
  // additionally freezes the queue's own rows (a running queue
  // is not edited mid-run).
  bool _queueRunning = false;

  // Where the current run stands, for its progress line: the
  // 0-based index of the job rendering now, the run's total,
  // and that job's label ("Exporting 2 of 3 — For WhatsApp…").
  int _queueRunIndex = 0;
  int _queueRunTotal = 0;
  String _queueCurrentLabel = '';

  @override
  void initState() {
    super.initState();
    // Keep the player, trim sliders and panels in step with the state.
    _state.addListener(_syncWithState);
    // Seed the Export panel's File name field from the project
    // (its remembered name, or the current default — wave 69).
    _seedExportNameField();
    // A state handed in by a test may already hold clips: point the
    // trim sliders and the preview at the selection right away.
    _syncWithState();
    // Load the My Looks shelf for the Filters panel's tiles
    // (fire-and-forget: the tiles appear when the answer lands).
    unawaited(_loadMyLooks());
    // Load the My Setups shelf for the Filters panel's rows
    // (fire-and-forget, the same habit).
    unawaited(_loadMySetups());
    // Load the My Stickers shelf for the Sticker panel's
    // thumbnails (fire-and-forget, the same habit).
    unawaited(_loadMyStickers());
    // Load the user's export presets for the Export panel's
    // Presets row (fire-and-forget, the same habit).
    unawaited(_loadExportPresets());
    // Load the My Brand kit for the panels' brand pieces
    // (fire-and-forget, the same habit).
    unawaited(_loadBrandKit());
    // Load the user's tool-line arrangement for the bottom
    // line (fire-and-forget, the same habit).
    unawaited(_loadToolLine());
    // Load the first-video guidance state: the library's
    // project count and the 'guided.done' flag (wave 46,
    // fire-and-forget, the same habit).
    unawaited(_loadGuideState());
    // An Ask command chosen on Home rides in with this
    // editor (wave 77): once the first frame stands, run
    // it through the same dispatch the editor's own Ask
    // panel uses — the user confirmed it in the shell's
    // sheet, so it runs without being asked twice.
    final askIntent = widget.initialAskIntent;
    if (askIntent != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_dispatchAskIntent(askIntent));
      });
    }
  }

  @override
  void dispose() {
    // Release the Text panel's text field controller.
    _titleController.dispose();
    // Release the Export panel's File name field controller.
    _exportNameController.dispose();
    // Stop listening to the editor state.
    _state.removeListener(_syncWithState);
    // Release the preview player and its listener.
    _detachPlayer();
    // Only dispose a state this screen created itself.
    if (_ownsState) _state.dispose();
    super.dispose();
  }

  // The player's listener: runs on every playback tick — refreshes
  // the time/seek UI as playback moves and loops playback inside the
  // trim window. Passed to the player as a method tear-off, which is
  // what lets _detachPlayer remove this exact callback later.
  void _onPlayerTick() {
    // The player this tick belongs to.
    final player = _player;
    // Nothing to do without a live, initialized player.
    if (player == null || !player.value.isInitialized) return;
    // Reached (or passed) the trim end: jump back to the trim start so
    // the preview loops over exactly the part that will be exported.
    if (player.value.position >= _playerTrimEnd &&
        _playerTrimEnd > _playerTrimStart) {
      player.seekTo(_playerTrimStart);
    }
    // Refresh the elapsed-time label and the seek slider.
    if (mounted) setState(() {});
  }

  // Detaches the listener and disposes the current player, if any.
  void _detachPlayer() {
    // Remove our listener first so no callback fires mid-dispose.
    _player?.removeListener(_onPlayerTick);
    // Free the player's native resources.
    _player?.dispose();
    // Forget the player and the clip it belonged to.
    _player = null;
    _playerClipId = null;
    _playerSourcePath = null;
    // The next player starts at normal speed until it is told otherwise.
    _playerSpeed = 1.0;
  }

  // Runs whenever the editor state changes: keeps the preview player and
  // the trim sliders pointed at the currently selected clip.
  void _syncWithState() {
    // The File name field follows the project's stored name
    // when it changed somewhere other than the field itself
    // (a Takes restore, an undo, a project swap): reseed from
    // the stored words, or back to the displayed default when
    // the stored name was cleared away. The field's own
    // typing never trips this — it moves the seed in step
    // (see _onExportNameChanged).
    final storedName = _state.project.exportName;
    if (storedName != _exportNameSeed) {
      _exportNameSeed = storedName;
      _exportNameTouched = storedName.isNotEmpty;
      _exportNameController.text =
          storedName.isNotEmpty ? storedName : _defaultExportNameBase();
    }
    // The clip currently selected in the editor state.
    final clip = _state.selectedClip;
    // While the Filters panel is open and no slider is being dragged,
    // the local slider positions mirror the state's look (so Undo and
    // preset taps are reflected in the panel immediately).
    if (_openPanel == _ToolPanel.filters && !_filterDragging) {
      final look = _state.project.filter;
      _fltBrightness = look.brightness;
      // The Fix section's slider rides the same mirror.
      _fltDenoise = _state.project.fix.denoise.toDouble();
      _fltContrast = look.contrast;
      _fltSaturation = look.saturation;
      _fltHighlights = look.highlights;
      _fltShadows = look.shadows;
      _fltSharpen = look.sharpen;
      _fltWarmth = look.warmth;
      _fltTint = look.tint;
      _fltBlackPoint = look.blackPoint.toDouble();
      _fltMidtones = look.midtones.toDouble();
      _fltWhitePoint = look.whitePoint.toDouble();
      _fltIntensity = look.intensity * 100;
      _fltCharacter = look.character * 100;
    }
    // The same mirroring for the Audio panel's music volume slider
    // (Undo and Remove are reflected at once; a drag is protected by
    // its flag, exactly like the filter sliders).
    if (_openPanel == _ToolPanel.audio && !_audioDragging) {
      _audioVolume = _state.project.audio.musicVolume;
    }
    // The same mirroring for the Overlay panel's window sliders
    // (Undo and Take-off are reflected at once; a drag is
    // protected by its flag, exactly like the trim sliders).
    if (_openPanel == _ToolPanel.overlay && !_ovlDragging) {
      final overlay = _state.project.overlay;
      _ovlStartSec = overlay.startSeconds;
      _ovlLengthSec = overlay.durationSeconds ??
          _remainingOverlaySeconds(overlay.startSeconds);
      _ovlChromaStrength = overlay.chromaStrength.toDouble();
      // The Free place sliders mirror the effective centre
      // (the free place, or the named spot's centre) as
      // percents — so an Undo or a grid tap is reflected at
      // once, exactly like the window sliders above.
      final centre = overlay.effectiveCentre;
      _ovlFreeX = centre.x * 100;
      _ovlFreeY = centre.y * 100;
    }
    // The same mirroring for the Voice Fix sliders: they follow
    // the SELECTED clip's stored fix (switching clips shows that
    // clip's numbers; a drag is protected by its own flag).
    if (_openPanel == _ToolPanel.audio && !_fixDragging) {
      final fix = _state.selectedClip?.audioFix;
      if (fix != null) {
        _fixGateDb = fix.gateThresholdDb;
        _fixRatio = fix.compRatio;
        _fixEqLow = fix.eqLow;
        _fixEqMid = fix.eqMid;
        _fixEqHigh = fix.eqHigh;
        // The Noise Fix dose rides the same mirror.
        _fixNoiseAmount = fix.noiseAmount.toDouble();
      }
    }
    // The same mirroring for the Effects panel's Amount slider:
    // it follows the SELECTED clip's stored amount (switching
    // clips shows that clip's number; a drag is protected by
    // its own flag).
    if (_openPanel == _ToolPanel.effects && !_fxDragging) {
      final amount = _state.selectedClip?.effectAmount;
      if (amount != null) _fxAmount = amount.toDouble();
    }
    // The same mirroring for the Trim panel's Split point
    // slider: it follows the state's split point for the
    // selected clip — most visibly right after a set SNAPPED
    // onto a marker, when the thumb jumps the last fraction
    // onto the marker's exact position (a drag is protected by
    // its own flag, exactly like the sliders above).
    if (_openPanel == _ToolPanel.trim && !_splitDragging) {
      final selected = _state.selectedClip;
      if (selected != null) {
        _splitPointSec =
            _state.splitOffsetFor(selected).inMilliseconds / 1000;
      }
    }
    // A committed edit replaces the Project object: if it is no
    // longer the one the sound check measured, those levels are
    // stale — retire them rather than let an old answer pose as
    // the current sound's measurement. (Selection changes do not
    // replace the project, so merely tapping another clip keeps
    // the levels.)
    if (_measuredLevels != null &&
        (!identical(_measuredProject, _state.project) ||
            _measuredPresetId != _selectedPreset?.id)) {
      _measuredLevels = null;
      _measureMessage = '';
    }
    // Selection moved to another clip: reset the trim sliders to it.
    if (clip?.id != _trimClipId) {
      _trimClipId = clip?.id;
      _trimStartSec = (clip?.trimStart.inMilliseconds ?? 0) / 1000;
      _trimEndSec = (clip?.trimEnd.inMilliseconds ?? 0) / 1000;
      // The Split point slider follows the selection too: the
      // new clip's point (its middle until the user sets one).
      if (clip != null) {
        _splitPointSec = _state.splitOffsetFor(clip).inMilliseconds / 1000;
      }
    }
    // Selection moved to another clip — or the selected clip's
    // SOURCE was swapped under the same id (a Replace, wave 57):
    // rebuild the preview player over the file that stands now.
    if (clip?.id != _playerClipId ||
        clip?.sourcePath != _playerSourcePath) {
      // Tear down the old player (listener + native resources).
      _detachPlayer();
      // Remember which clip the new player belongs to, and the
      // file it plays.
      _playerClipId = clip?.id;
      _playerSourcePath = clip?.sourcePath;
      if (clip != null) {
        // Remember the trim window the preview must stay inside.
        _playerTrimStart = clip.trimStart;
        _playerTrimEnd = clip.trimEnd;
        // Remember the speed the preview must play at.
        _playerSpeed = clip.speed;
        // Create the player for the newly selected clip's file.
        final controller = VideoPlayerController.file(File(clip.sourcePath));
        _player = controller;
        // Follow playback for the time/seek UI and trim looping.
        controller.addListener(_onPlayerTick);
        // Load the video, then start it at the trim start so the user
        // sees exactly the part that will be exported.
        controller.initialize().then((_) {
          // The user may have moved on while this was loading.
          if (!mounted || _player != controller) return;
          controller.seekTo(clip.trimStart);
          // Play at the clip's chosen speed, like the export will.
          controller.setPlaybackSpeed(clip.speed);
          setState(() {});
        }).catchError((Object _) {
          // A clip that cannot play (missing/corrupt file) must not
          // crash the screen — the preview just stays on its
          // "loading" state and every other tool keeps working.
        });
      }
    } else if (clip != null && _player != null) {
      // Same clip, but its trim window or speed changed (a trim drag
      // just landed, or the Speed tool was used): follow the change.
      final trimChanged = clip.trimStart != _playerTrimStart ||
          clip.trimEnd != _playerTrimEnd;
      final speedChanged = clip.speed != _playerSpeed;
      if (trimChanged || speedChanged) {
        // Remember the new window and speed.
        _playerTrimStart = clip.trimStart;
        _playerTrimEnd = clip.trimEnd;
        _playerSpeed = clip.speed;
        // A new speed applies to the running player at once.
        if (speedChanged) _player!.setPlaybackSpeed(clip.speed);
        // A new trim window restarts playback from its start.
        if (trimChanged) _player!.seekTo(clip.trimStart);
      }
    }
    // Repaint with the new state.
    if (mounted) setState(() {});
  }

  // The "Add Video" flow: pick one or more videos, probe each for its
  // duration/size/audio, and put them on the timeline.
  Future<void> _addVideos() async {
    // file_picker 13.x: pickFiles returns the chosen files directly
    // (an empty list when the user cancels) and allows multiple picks.
    final files = await FilePicker.pickFiles(type: FileType.video);
    // The user cancelled the picker: nothing to do.
    if (files.isEmpty) return;

    // Show the busy state on the Add Video tool while probing.
    setState(() => _importing = true);
    // Clips that probed successfully, in pick order.
    final newClips = <Clip>[];
    // First import problem, if any — reported plainly at the end.
    String? importError;
    for (final file in files) {
      // Path of the picked file (null on platforms that stream bytes).
      final path = file.path;
      if (path == null) continue;
      try {
        // Read the file's duration/size/audio facts.
        final info = await _probe.probe(path);
        // Build the timeline clip from those facts.
        newClips.add(_state.makeClip(
          sourcePath: path,
          fileName: file.name,
          sourceDuration: info.duration,
          sourceWidth: info.width,
          sourceHeight: info.height,
          hasAudio: info.hasAudio,
        ));
      } catch (e) {
        // One bad file must not block the others; report it plainly.
        importError = 'Could not add ${file.name}: $e';
      }
    }
    // The screen may be gone by now (it cannot be, but stay safe).
    if (!mounted) return;
    // Busy state off.
    setState(() => _importing = false);
    // Put the good clips on the timeline (this also selects the first).
    if (newClips.isNotEmpty) {
      _state.addClips(newClips);
    }
    // Tell the user about any file that failed, with the real reason.
    if (importError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(importError)),
      );
    }
  }

  // Bakes a motion [track]'s frames for the export: one PNG per
  // sampled moment of the track's window (the timing's span of a
  // video [videoSeconds] long), each drawn by [render] at that
  // moment's scale into its own temp file, and the step each frame
  // stays for. The sampling maths is the model's shared one
  // (motionSampleStep / motionSampleCount — a tenth of a second,
  // widened past 120 frames), so the bake and the moves the panel
  // authored always agree about the window.
  Future<(List<OverlayMotionFrame>, Duration)> _bakeMotionFrames({
    required MotionTrack track,
    required TitleTiming timing,
    required double videoSeconds,
    required String filePrefix,
    required Future<String> Function(double scale, String outputPath)
        render,
  }) async {
    // The window the track plays over, in seconds.
    final window = titleWindowSeconds(timing, videoSeconds);
    // The sampling step and how many frames cover the window.
    final step = motionSampleStep(window);
    final count = motionSampleCount(window);
    // One baked frame per sample, in order.
    final frames = <OverlayMotionFrame>[];
    for (var k = 0; k < count; k++) {
      // This sample's centre and scale, from the track itself.
      final sample = track.sample(k * step);
      // The frame's PNG, drawn at the sample's scale.
      final path = await render(
        sample.scale,
        '${Directory.systemTemp.path}/${filePrefix}_$k.png',
      );
      frames.add(OverlayMotionFrame(
        pngPath: path,
        centerX: sample.x,
        centerY: sample.y,
      ));
    }
    // The frames plus the step the builder's windows are cut by.
    return (
      frames,
      Duration(
        microseconds: (step * Duration.microsecondsPerSecond).round(),
      ),
    );
  }

  // Draws the export’s overlay PNGs: the project’s title and
  // sticker, each rendered at [exportWidth] — the frame width of
  // the export being built, so the overlays scale with the frame
  // exactly as the Text and Sticker panels promised. The main
  // export passes its own canvas width; the draft passes its
  // halved width (see _exportDraft). Returns (null, null, false)
  // for a project with neither — the ordinary case, whose export
  // arguments stay exactly what they have always been. The third
  // answer is the photo-sticker gap: true when the sticker is
  // one of the user's own photos whose file is no longer on the
  // phone — the sticker is then simply not drawn, and the
  // caller names the gap in its result line (the missing-part
  // rule: never a silent swap, never a failed export).
  Future<(TitleOverlay?, StickerOverlay?, bool)> _renderOverlays(
    Project project,
    int exportWidth,
  ) async {
    // When the project has a title, draw it into a PNG first — the
    // builder overlays that picture on the joined video. The PNG is
    // drawn at the export's own width so the title scales with the
    // frame exactly as the Text panel promised. A Typewriter title
    // draws one PNG per growing prefix of its words instead (each
    // into its own file — the builder steps through them all), and
    // the overlay carries the animation choice either way.
    TitleOverlay? titleOverlay;
    if (project.title.hasTitle) {
      // A title with a MOTION track bakes one PNG per sampled
      // moment of the track instead (each at that moment's
      // scale, into its own file — the builder steps through
      // them at their sampled centres). The track replaces the
      // entrance animation outright, so neither the Typewriter
      // prefixes nor a plain render happen for it — the panel's
      // Movement small print says so where the choice is made.
      if (project.title.motion != null &&
          project.title.motion!.hasMotion) {
        // The baked frames and their step.
        final (frames, step) = await _bakeMotionFrames(
          track: project.title.motion!,
          timing: project.title.timing,
          videoSeconds: project.totalDuration.inMilliseconds / 1000,
          filePrefix: 'editor_title_mo',
          render: (scale, outputPath) => _titleRenderer.render(
            settings: project.title,
            exportWidth: exportWidth,
            outputPath: outputPath,
            scale: scale,
          ),
        );
        titleOverlay = TitleOverlay(
          // The first frame's PNG (kept for the record; the
          // builder steps through the frames).
          pngPath: frames.first.pngPath,
          position: project.title.position,
          timing: project.title.timing,
          animation: project.title.animation,
          motionFrames: frames,
          motionStep: step,
        );
      } else if (project.title.animation == TitleAnimation.typewriter &&
          project.title.bend == 0) {
        // The growing prefixes of the title's words, in order.
        final prefixes = project.title.typewriterPrefixes;
        // One drawn PNG per prefix, each in its own temp file.
        // The prefixes draw WITHOUT the title's effect and the
        // finished word (the last prefix) carries it: an effect
        // is a whole-image transformation of the whole title, so
        // it lands with the completed word — the Text panel's
        // typewriter note says so where the choices meet.
        final paths = <String>[];
        for (var k = 0; k < prefixes.length; k++) {
          paths.add(await _titleRenderer.render(
            settings: project.title.copyWith(
              text: prefixes[k],
              effect: k == prefixes.length - 1
                  ? project.title.effect
                  : TitleEffect.none,
            ),
            exportWidth: exportWidth,
            outputPath: '${Directory.systemTemp.path}'
                '/editor_title_tw_$k.png',
          ));
        }
        titleOverlay = TitleOverlay(
          // The full title's PNG (the last prefix IS the full
          // text) — the builder steps through the frames.
          pngPath: paths.last,
          position: project.title.position,
          timing: project.title.timing,
          animation: TitleAnimation.typewriter,
          prefixPngPaths: paths,
          typewriterStep: project.title.typewriterStep,
        );
      } else {
        // The plain single render. A bent title renders whole
        // here too (its letters sit on an arc), so a Typewriter
        // bent title takes this path and simply APPEARS for its
        // timing window — the panel's small print says so where
        // the two choices meet. Rise and Fade bend happily: they
        // move the whole PNG, arc and all.
        final pngPath = await _titleRenderer.render(
          settings: project.title,
          exportWidth: exportWidth,
        );
        titleOverlay = TitleOverlay(
          pngPath: pngPath,
          position: project.title.position,
          timing: project.title.timing,
          animation: project.title.animation,
        );
      }
    }
    // When the project has a sticker, draw it into a PNG too —
    // the emoji glyph, the badge pill when a badge is the
    // chosen sticker, or the user's own photo resized when a
    // photo is the chosen sticker — at the export's own width,
    // exactly like the title, so it scales with the frame. A
    // sticker with a MOTION track bakes one PNG per sampled
    // moment instead — the title's baking, shared (see
    // _bakeMotionFrames).
    StickerOverlay? stickerOverlay;
    // The photo-sticker gap (see the method's note): true when
    // the sticker is a photo whose file has left the phone.
    var stickerImageMissing = false;
    if (project.sticker.hasSticker) {
      // The sticker as chosen (emoji, badge or photo).
      final sticker = project.sticker;
      // Draws the sticker at one scale into one file: the badge
      // pill, the resized photo, or the emoji glyph — the one
      // three-way choice every sticker render below shares.
      Future<String> drawSticker(double scale, String? outputPath) {
        if (sticker.badge != null) {
          return _titleRenderer.renderBadge(
            badge: sticker.badge!,
            size: sticker.size,
            exportWidth: exportWidth,
            outputPath: outputPath,
            scale: scale,
          );
        }
        if (sticker.imagePath.isNotEmpty) {
          return _titleRenderer.renderImageSticker(
            imagePath: sticker.imagePath,
            size: sticker.size,
            exportWidth: exportWidth,
            outputPath: outputPath,
            scale: scale,
          );
        }
        return _titleRenderer.renderSticker(
          emoji: sticker.emoji,
          size: sticker.size,
          exportWidth: exportWidth,
          outputPath: outputPath,
          scale: scale,
        );
      }

      if (sticker.imagePath.isNotEmpty &&
          !File(sticker.imagePath).existsSync()) {
        // A photo sticker whose file is gone cannot be drawn:
        // no overlay at all, and the gap rides back in the
        // third answer for the caller to name (see above).
        stickerImageMissing = true;
      } else if (sticker.motion != null && sticker.motion!.hasMotion) {
        // The baked frames and their step: the sticker, drawn
        // at each moment's scale.
        final (frames, step) = await _bakeMotionFrames(
          track: sticker.motion!,
          timing: sticker.timing,
          videoSeconds: project.totalDuration.inMilliseconds / 1000,
          filePrefix: 'editor_sticker_mo',
          render: drawSticker,
        );
        stickerOverlay = StickerOverlay(
          // The first frame's PNG (kept for the record; the
          // builder steps through the frames).
          pngPath: frames.first.pngPath,
          position: sticker.position,
          timing: sticker.timing,
          motionFrames: frames,
          motionStep: step,
        );
      } else {
        final pngPath = await drawSticker(1.0, null);
        stickerOverlay = StickerOverlay(
          pngPath: pngPath,
          position: sticker.position,
          timing: sticker.timing,
        );
      }
    }
    // The two overlays, either of which may be null, and the
    // photo-sticker gap flag (see above).
    return (titleOverlay, stickerOverlay, stickerImageMissing);
  }

  // Draws the export's caption PNGs: one per caption line the
  // video will show, each rendered through the TITLE renderer at
  // [exportWidth] — a caption line is a title at the bottom of
  // the frame in the caption style (its size, colour and bar /
  // plain backing), so the captions scale with the frame exactly
  // as the Text panel promises titles do. The lines used are the
  // settings' own export set (linesForDuration: worded lines
  // only, windows pinned to the video), so what is drawn here
  // and what the .srt sidecar carries can never disagree. Each
  // line's PNG goes to its OWN temp file — the renderer's
  // default name is shared, and the builder reads every line's
  // PNG as its own input.
  //
  // Returns an empty list when the project has no captions to
  // draw (off, or no worded lines): the builder is then handed
  // no captions at all and the export's arguments stay exactly
  // what they have always been.
  Future<List<CaptionOverlay>> _renderCaptions(
    Project project,
    int exportWidth,
  ) async {
    // Nothing to draw: no captions at all.
    if (!project.captions.hasCaptions) return const [];
    // The captions as the export will use them.
    final captions = project.captions;
    // The video's length in fractional seconds.
    final totalSeconds = project.totalDuration.inMilliseconds / 1000;
    // The lines that will show, in order, windows pinned.
    final lines = captions.linesForDuration(totalSeconds);
    // One drawn overlay per line, in the lines' order (the
    // builder lays them down in this order, so an overlapping
    // later line draws on top — the model's rule).
    final overlays = <CaptionOverlay>[];
    for (var k = 0; k < lines.length; k++) {
      // This line's words, drawn in the shared caption style.
      final line = lines[k];
      // The CLIPPER look (wave 68) draws through the caption
      // renderer, not the title path: one PNG per highlight
      // window when the line carries word timings — each
      // window's PNG lights its own word in the accent
      // yellow, so the yellow walks the line as the speech
      // does — and one whole-line PNG when it does not. The
      // standard look's path below is untouched, byte for
      // byte.
      if (captions.style.look == CaptionLook.clipper) {
        // This line's highlight windows (empty when the line
        // has no word timings).
        final windows = captionHighlightWindows(line);
        if (windows.isEmpty) {
          // The whole line, unlit, for its whole window.
          final pngPath = await _titleRenderer.renderCaption(
            text: line.text,
            size: captions.style.size.titleSize,
            exportWidth: exportWidth,
            outputPath: '${Directory.systemTemp.path}'
                '/editor_caption_$k.png',
          );
          overlays.add(
            CaptionOverlay(
              pngPath: pngPath,
              startSeconds: line.startSeconds,
              endSeconds: line.endSeconds,
            ),
          );
        } else {
          // One PNG per word window, its own word lit.
          for (var w = 0; w < windows.length; w++) {
            final pngPath = await _titleRenderer.renderCaption(
              text: line.text,
              size: captions.style.size.titleSize,
              exportWidth: exportWidth,
              highlightWord: w,
              outputPath: '${Directory.systemTemp.path}'
                  '/editor_caption_${k}_$w.png',
            );
            overlays.add(
              CaptionOverlay(
                pngPath: pngPath,
                startSeconds: windows[w].$1,
                endSeconds: windows[w].$2,
              ),
            );
          }
        }
        continue;
      }
      final pngPath = await _titleRenderer.render(
        settings: TitleSettings(
          text: line.text,
          // A caption's place: the bottom of the frame.
          position: TitlePosition.bottom,
          // The caption style, translated into the title's own
          // choices (the model's mappings).
          size: captions.style.size.titleSize,
          color: captions.style.color,
          style: captions.style.background.titleStyle,
        ),
        exportWidth: exportWidth,
        // This line's own file (see the note above).
        outputPath: '${Directory.systemTemp.path}'
            '/editor_caption_$k.png',
      );
      overlays.add(
        CaptionOverlay(
          pngPath: pngPath,
          startSeconds: line.startSeconds,
          endSeconds: line.endSeconds,
        ),
      );
    }
    return overlays;
  }

  // Loads the user's export presets from the store into the
  // panel's state. Fire-and-forget from the callers: a failed
  // read leaves the row as it was rather than disturbing the
  // editing.
  Future<void> _loadExportPresets() async {
    try {
      // The shelf as stored (newest first).
      final presets = await _exportPresetStore.load();
      // A disposed screen keeps nothing.
      if (!mounted) return;
      setState(() => _userPresets = presets);
    } catch (_) {
      // A shelf that will not read is an empty shelf on screen;
      // the editing itself is never disturbed by it.
    }
  }

  // The view one render of [project] goes through while a
  // preset is selected: the project copy carrying the preset's
  // quality / even-out deltas (the model decides — a preset
  // overriding neither returns the project itself), and the
  // preset's canvas size override for the command builder
  // (null = the project's own canvas). With NO preset selected
  // this is the project itself and a null override, so every
  // command built from it is byte-identical to the ones the
  // app has always built.
  (Project, ({int width, int height})?) _exportView(Project project) {
    // The panel's renders go through the SELECTED preset.
    return _exportViewFor(project, _selectedPreset);
  }

  // The view one render of [project] goes through while
  // [preset] is the render's preset — the general form of
  // _exportView, split out for the export queue (wave 36),
  // whose jobs each render through their OWN preset rather
  // than the panel's selected one. A null preset is the
  // project itself and a null override.
  (Project, ({int width, int height})?) _exportViewFor(
    Project project,
    ExportPreset? preset,
  ) {
    if (preset == null) return (project, null);
    return (preset.projectForExport(project), preset.canvasSize);
  }

  // The Gallery display name for one render of [kind] (saved
  // with [extension]): with no preset selected, the dated name
  // the app has always used ([fallback] is that kind's own
  // helper from media_saver.dart); with a preset selected, the
  // preset's pattern rendered with this project's name, the
  // preset's name, the render's kind and now. A pattern that
  // sanitises away to a name with no letter or digit in it at
  // all (a pattern of pure punctuation) falls back to the
  // dated name too — a file must have a name a person can read.
  String _presetFileName(
    ExportPresetKind kind,
    String extension,
    String Function(DateTime) fallback,
  ) {
    // The panel's renders are named through the SELECTED
    // preset (the general form below does the work).
    return _presetFileNameFor(_selectedPreset, kind, extension, fallback);
  }

  // The Gallery display name for one render of [kind] through
  // [preset] — the general form of _presetFileName, split out
  // for the export queue (wave 36), whose jobs are each named
  // through their OWN preset. A null preset is the dated name.
  String _presetFileNameFor(
    ExportPreset? preset,
    ExportPresetKind kind,
    String extension,
    String Function(DateTime) fallback,
  ) {
    final now = DateTime.now();
    if (preset == null) return fallback(now);
    // The pattern, rendered for this render.
    final rendered = renderExportFilename(
      pattern: preset.filenamePattern,
      // The project's library name, or the library's default
      // when this editor stands alone (see the widget field).
      projectName: widget.projectName ?? 'My Project',
      presetName: preset.name,
      kind: kind,
      when: now,
      extension: extension,
    );
    // The name without its extension: it must hold at least
    // one letter or digit to be a name at all.
    final base = rendered.name.substring(
      0,
      rendered.name.length - extension.length - 1,
    );
    if (!base.contains(RegExp(r'[A-Za-z0-9]'))) return fallback(now);
    return rendered.name;
  }

  // The base (no ".mp4") of the name the app would give the
  // main export RIGHT NOW: the selected preset's pattern name,
  // or the dated default with none selected — exactly the
  // computation _export itself makes, read for the File name
  // field's pre-fill (wave 69).
  String _defaultExportNameBase() {
    // The full default display name for this moment.
    final full = _presetFileName(
      ExportPresetKind.video,
      'mp4',
      exportDisplayName,
    );
    // Strip the ".mp4" the field shows as its suffix instead.
    return full.toLowerCase().endsWith('.mp4')
        ? full.substring(0, full.length - 4)
        : full;
  }

  // Seeds the File name field from the project this editor
  // opened with (initState): the remembered name when the
  // project carries one — the field then holds a USER's name
  // (_exportNameTouched) — or the current default, displayed
  // but not chosen.
  void _seedExportNameField() {
    // The name stored on the project ('' = none chosen yet).
    final stored = _state.project.exportName;
    // Remember what the field was seeded with (the sync rule).
    _exportNameSeed = stored;
    if (stored.isNotEmpty) {
      _exportNameTouched = true;
      _exportNameController.text = stored;
    } else {
      _exportNameTouched = false;
      _exportNameController.text = _defaultExportNameBase();
    }
  }

  // The File name field was typed in: the words are the
  // user's now — remembered on the project at once (see
  // EditorState.setExportName: saved, but not an undo step),
  // and this export-name seed moves with them so the state
  // sync never mistakes the echo for an outside change.
  void _onExportNameChanged(String text) {
    _exportNameTouched = true;
    _exportNameSeed = text;
    _state.setExportName(text);
  }

  // The display name the main export is saved under (wave
  // 69): with a user-chosen name in the field, that name —
  // cleaned by the shared rules, the ".mp4" put back on —
  // wins over every default; without one, the name the app
  // would have used anyway ([defaultName], computed by the
  // caller exactly as before this wave). Either way the
  // result is uniquified against the Gallery, so an export
  // never silently overwrites a file already in the album.
  Future<String> _mainExportDisplayName(String defaultName) async {
    // The name before the Gallery check: the default, unless
    // the field holds a chosen name.
    var name = defaultName;
    if (_exportNameTouched) {
      // The field's words, trimmed of the ends.
      var typed = _exportNameController.text.trim();
      // A typed ".mp4" ending is the suffix's business, not
      // the name's — the extension is put back on below, once.
      if (typed.toLowerCase().endsWith('.mp4')) {
        typed = typed.substring(0, typed.length - 4);
      }
      // A field cleared back to empty is "no name chosen"
      // again: the default speaks (and stays what the next
      // open pre-fills, the stored name being empty too).
      if (typed.isNotEmpty) {
        name = cleanExportName('$typed.mp4', defaultName);
      }
    } else {
      // Untouched: the field DISPLAYS the name this export is
      // about to use, so what the user reads is what happens.
      _exportNameController.text = defaultName.toLowerCase().endsWith('.mp4')
          ? defaultName.substring(0, defaultName.length - 4)
          : defaultName;
    }
    // Cleaned (a no-op for app-made names) and uniquified
    // against the album, like every save in this wave.
    return _galleryNameFor(name, 'video');
  }

  // The final Gallery name for one save of [displayName] into
  // the album of [kind] ('video', 'image' or 'audio' — the
  // MediaSaver probe's kinds): the name cleaned by the shared
  // rules, then made unique against the names the album
  // already holds, probed one candidate at a time through the
  // platform side. The probe answering "cannot tell" counts
  // as "free" (see MediaSaver.galleryNameExists), so on a
  // build without the probe the save proceeds under the
  // cleaned name exactly as it always has.
  Future<String> _galleryNameFor(String displayName, String kind) async {
    // Cleaned first: app-made names pass through unchanged,
    // and a name can only be probed in its final shape.
    final cleaned = cleanExportName(displayName, displayName);
    // The candidates the album is already known to hold
    // (probed and taken) — the pure uniquifier reads this set.
    final taken = <String>{};
    // Probe until a free candidate stands. Bounded: a name
    // with a hundred siblings is a library problem, not this
    // save's — the last candidate then goes out unprobed.
    for (var attempt = 0; attempt < 100; attempt++) {
      // The first candidate not already known to be taken.
      final candidate = uniqueExportName(cleaned, taken.contains);
      // Ask the album about this exact candidate.
      final exists = await _mediaSaver.galleryNameExists(
        kind: kind,
        displayName: candidate,
      );
      // Free: this is the name the file is saved under.
      if (!exists) return candidate;
      // Taken: remember it and let the uniquifier move on.
      taken.add(candidate);
    }
    // The bound ran out (see the note above).
    return uniqueExportName(cleaned, taken.contains);
  }

  // Tapping a preset chip: selects the preset, or deselects it
  // when it was already the selected one (the row's way back to
  // "no preset"). A selection change retires the sound check's
  // levels at once — they measured a different export than the
  // one now selected (see _measuredPresetId).
  void _togglePreset(ExportPreset preset) {
    setState(() {
      _selectedPreset =
          _selectedPreset?.id == preset.id ? null : preset;
      // The check's answer described another selection: retire.
      _measuredLevels = null;
      _measureMessage = '';
      _measuredPresetId = null;
      // The File name field, while it holds no name of the
      // user's, displays the default — which this selection
      // just changed (a preset names the file by its pattern).
      if (!_exportNameTouched) {
        _exportNameController.text = _defaultExportNameBase();
      }
    });
  }

  // The "Save current as preset" flow: a dialog asks for the
  // name and the file-name pattern (with the unknown-word
  // warnings live under the pattern field), then the project's
  // CURRENT export choices — its canvas size as it resolves
  // now, its quality, its even-out choice — are stored as a
  // user preset of the main video kind, and the new preset is
  // selected, so the very next export shows what it does.
  Future<void> _saveCurrentAsPreset() async {
    // The project whose choices are being captured.
    final project = _state.project;
    // The name the dialog suggests: the next number on the
    // user's own shelf.
    final suggested = 'My Preset ${_userPresets.length + 1}';
    // The dialog's answer (null = cancelled). The dialog is
    // its own StatefulWidget so its controllers die with it
    // (the name-dialog lesson).
    final answer = await showDialog<({String name, String pattern})>(
      context: context,
      builder: (_) => _SaveExportPresetDialog(suggestedName: suggested),
    );
    if (answer == null || !mounted) return;
    // A blank name keeps the suggestion; a blank pattern keeps
    // the default pattern — a preset is never saved nameless
    // or patternless.
    final name = answer.name.trim().isEmpty ? suggested : answer.name.trim();
    final pattern = answer.pattern.trim().isEmpty
        ? ExportPreset.defaultFilenamePattern
        : answer.pattern.trim();
    // The preset itself: an id minted now (the store matches
    // deletes on it), the main video kind (the panel's canvas /
    // quality / even-out choices ARE the main export's), and
    // the captured choices as the deltas.
    final preset = ExportPreset(
      id: 'user-${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      kind: ExportPresetKind.video,
      canvasSize: project.canvasSize(),
      quality: project.quality,
      evenOutLoudness: project.evenOutLoudness,
      filenamePattern: pattern,
    );
    // Store it and show the shelf as it now stands, with the
    // new preset selected.
    final presets = await _exportPresetStore.addPreset(preset);
    if (!mounted) return;
    setState(() {
      _userPresets = presets;
      _selectedPreset = preset;
    });
  }

  // A user preset chip's long-press delete flow: a confirm
  // dialog that says plainly what is and is NOT removed — the
  // saved preset goes; no project changes. (Built-in chips
  // never offer this: they are data, not the user's to delete.)
  Future<void> _deleteUserPreset(ExportPreset preset) async {
    // The dialog's answer (null/false = keep).
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this preset?'),
        content: Text(
          '“${preset.name}” will be removed from Presets. '
          'Your projects are not changed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep'),
          ),
          FilledButton(
            // The destructive choice wears the error colour (the
            // app shell's project delete habit).
            style: FilledButton.styleFrom(
              backgroundColor:
                  Theme.of(dialogContext).colorScheme.error,
              foregroundColor:
                  Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    // Remove it and show the shelf as it now stands; a deleted
    // selection goes with it (back to "no preset").
    final presets = await _exportPresetStore.deletePreset(preset);
    if (!mounted) return;
    setState(() {
      _userPresets = presets;
      if (_selectedPreset?.id == preset.id) _selectedPreset = null;
    });
  }

  // Looks a preset up by id among the built-ins and the
  // user's own shelf — the queue's jobs name their preset by
  // id and resolve it when they RUN (a preset deleted after
  // queueing is simply gone, and its job renders plain).
  ExportPreset? _presetById(String? id) {
    // A null id is the plain export — no lookup at all.
    if (id == null) return null;
    for (final preset in [...ExportPreset.builtIns, ..._userPresets]) {
      if (preset.id == id) return preset;
    }
    return null;
  }

  // The queue's "Add this export to queue" tap: lines up the
  // CURRENT selection — the selected preset, or the plain
  // export when none is selected — as a new job at the end of
  // the queue. The queue's cap refuses quietly here because
  // the button itself sleeps at the cap (see the panel).
  void _addCurrentExportToQueue() {
    // The selection this job will render through.
    final preset = _selectedPreset;
    // The job: an id minted now (the queue and the error map
    // match on it), the preset's id, and the label its row
    // and the run's progress line will speak.
    final job = ExportJob(
      id: 'job-${DateTime.now().microsecondsSinceEpoch}',
      presetId: preset?.id,
      label: preset?.name ?? 'Plain export',
    );
    setState(() {
      _exportQueue.add(job);
    });
  }

  // A queue row's ✕ tap: the job leaves the queue, and any
  // error it was carrying goes with it.
  void _removeQueueJob(ExportJob job) {
    setState(() {
      _exportQueue.remove(job.id);
      _queueJobErrors.remove(job.id);
    });
  }

  // The queue's "Export all" run: works through the lined-up
  // jobs ONE BY ONE, each rendered through the very core the
  // single Export button drives (_renderMainExport) with the
  // job's own preset and its own claimed Gallery name. A job
  // that succeeds leaves the queue; a job that fails STAYS,
  // wearing its real error in its row, and the run CONTINUES
  // with the next job — one bad render never eats the rest of
  // the queue. At the end the result box speaks the summary
  // count. Share / Post to TikTok end on the LAST successful
  // job's file: the core remembers each success as it lands,
  // and a later failure never overwrites it.
  Future<void> _exportAllQueued() async {
    // The project being exported (clips + canvas + quality).
    final project = _state.project;
    // Every clip ignored: nothing would render — the same
    // plain-words refusal every export flow shares.
    if (_refuseWhenAllIgnored(project)) return;
    // Nothing lined up, or a run already working: no-op.
    if (_exportQueue.isEmpty || _queueRunning) return;
    // The jobs this run works through, in order — a snapshot,
    // because the queue itself changes as jobs finish.
    final jobs = List<ExportJob>.of(_exportQueue.jobs);
    setState(() {
      _queueRunning = true;
      _queueRunTotal = jobs.length;
      _queueRunIndex = 0;
      _queueCurrentLabel = jobs.first.label;
      // The run reports through the panel's own progress and
      // result box, like every export — the busy half of
      // _beginExportState, opened here so the run can leave
      // _lastExportPath to the core's successes (it starts
      // pointing at the previous export, and each successful
      // job replaces it; the captions sidecar restarts empty
      // for the same reason).
      _exporting = true;
      _exportProgress = 0;
      _exportMessage = '';
      _exportFailed = false;
      _openPanel = _ToolPanel.export;
      _lastExportSrtPath = null;
      // Jobs about to be (re)tried lose their old error lines.
      for (final job in jobs) {
        _queueJobErrors.remove(job.id);
      }
    });
    // The names claimed within THIS run: two jobs naming
    // alike get " (2)", " (3)" on the later ones (see the
    // model's ExportNameClaims).
    final nameClaims = ExportNameClaims();
    // The summary's two counts.
    var savedCount = 0;
    var failedCount = 0;
    // Whether any job's video was made without its sticker
    // because the sticker's photo is gone (the gap the summary
    // names once, however many jobs it touched).
    var stickerMissing = false;
    // How many placed animated stickers (wave 78) the whole
    // run left out because their files are gone (the summary
    // names the total once, in the model's words).
    var animatedMissingTotal = 0;
    for (var i = 0; i < jobs.length; i++) {
      // A disposed screen stops the run where it stands.
      if (!mounted) return;
      // The job rendering now.
      final job = jobs[i];
      setState(() {
        _queueRunIndex = i;
        _queueCurrentLabel = job.label;
        _exportProgress = 0;
      });
      // The job's preset as it stands NOW (a preset deleted
      // since queueing renders plain — its deltas went with
      // it — rather than failing the run).
      final preset = _presetById(job.presetId);
      // The name this job's file gets: its preset's pattern
      // (or the dated name), claimed within this run — then
      // uniquified against the Gallery itself (wave 69), so a
      // queued name that already sits in the album from an
      // earlier session gains a suffix instead of overwriting
      // that file on the plain-copy save route.
      final displayName = await _galleryNameFor(
        nameClaims.claim(
          _presetFileNameFor(
            preset,
            ExportPresetKind.video,
            'mp4',
            exportDisplayName,
          ),
        ),
        'video',
      );
      if (!mounted) return;
      // The render + save, through the single export's own
      // core — byte-identical commands to a hand-tapped export
      // of the same preset.
      final outcome = await _renderMainExport(
        project: project,
        preset: preset,
        displayName: displayName,
      );
      if (!mounted) return;
      // A video this run made without its sticker (its photo
      // gone): the summary names the gap once (see below).
      if (outcome.rendered && outcome.stickerImageMissing) {
        stickerMissing = true;
      }
      // The run's animated-sticker gaps add up the same way.
      if (outcome.rendered) {
        animatedMissingTotal += outcome.animatedStickersMissing;
      }
      if (outcome.saved) {
        // A finished job leaves the queue.
        savedCount++;
        setState(() => _exportQueue.remove(job.id));
      } else {
        // A failed job STAYS, wearing its real error — the
        // render's own words, or the saver's reason when the
        // file was made but could not be delivered — and the
        // run moves on to the next job regardless.
        failedCount++;
        setState(() {
          _queueJobErrors[job.id] = outcome.rendered
              ? 'Your video was made, but it could not be saved '
                  'to the Gallery:\n${outcome.error}'
              : outcome.error ?? 'Export failed';
        });
      }
    }
    if (!mounted) return;
    // The summary, in the panel's result box: green when the
    // whole queue landed, red when anything failed. The
    // photo-sticker gap rides under the counts when any job's
    // video was made without its sticker (the missing-part
    // rule — the same words the single export speaks).
    setState(() {
      _queueRunning = false;
      _exporting = false;
      _exportProgress = 0;
      _exportFailed = failedCount > 0;
      _exportMessage = 'Done — $savedCount saved, $failedCount failed.'
          '${stickerMissing ? '\n$stickerImageMissingVideoMessage' : ''}'
          '${animatedMissingTotal > 0 ? '\n${animatedStickerMissingMessage(animatedMissingTotal)}' : ''}';
    });
    // A queue run that saved anything is an export too: the
    // guided first run ends here as surely as at the single
    // Export button (wave 46).
    if (savedCount > 0) _markGuidedDone();
  }

  // The "Export Video" flow: build the ffmpeg command, run it, then —
  // the step v1.0.0 was missing — save the finished video into the
  // phone's Gallery so the user can actually find it. The result box
  // speaks plain words only; a failure shows the REAL error text
  // (LESSONS.md rule 3), never a raw internal path.
  //
  // The render + save itself lives in _renderMainExport — the core
  // this flow shares with the export queue's run (wave 36) — so a
  // queued job renders EXACTLY the way this button does. This flow
  // only opens the panel's busy state and phrases the outcome.
  Future<void> _export() async {
    // The project being exported (clips + canvas + quality).
    final project = _state.project;
    // Every clip ignored: nothing would render — refuse in plain
    // words in the Export panel instead of starting a doomed
    // render (see _refuseWhenAllIgnored, the refusal every export
    // flow shares).
    if (_refuseWhenAllIgnored(project)) return;

    // Reset the export UI: busy, no stale message, and the Export
    // panel open so the user watches progress where it happens
    // (see _beginExportState, the opening every export flow
    // shares).
    _beginExportState();

    // The Gallery name this export is saved under: the File
    // name field's chosen name when the user typed one, else
    // the selected preset's pattern, or the dated name with
    // none selected — cleaned and uniquified against the
    // album either way (wave 69, see _mainExportDisplayName).
    // Computed ONCE, here, and handed to the core — the save and
    // the captions sidecar both wear it, so the pair always
    // matches (the core used to ask twice, once per step).
    final displayName = await _mainExportDisplayName(
      _presetFileName(
        ExportPresetKind.video,
        'mp4',
        exportDisplayName,
      ),
    );
    if (!mounted) return;
    // The render + save, through the selected preset.
    final outcome = await _renderMainExport(
      project: project,
      preset: _selectedPreset,
      displayName: displayName,
    );
    if (!mounted) return;
    // The render itself failed: ffmpeg's real error, and there
    // is no video to save or share.
    if (!outcome.rendered) {
      setState(() {
        _exporting = false;
        _exportFailed = true;
        _exportMessage = 'Export failed:\n${outcome.error}';
      });
      return;
    }
    // The video WAS made but could not reach the Gallery: say so
    // with the real reason, in red — and the Share button below
    // still lets the user send the video out of the app (the
    // core remembered the file for it).
    // The photo-sticker gap, when there is one: the video WAS
    // made, without its sticker, and the result line names the
    // gap in the model's exact words (the missing-part rule) —
    // whichever of the two endings below the export took.
    final stickerNote = outcome.stickerImageMissing
        ? '\n$stickerImageMissingVideoMessage'
        : '';
    // The animated-sticker gap, when there is one: the video
    // WAS made, without those stickers, and the result line
    // names the gap in the model's exact words (the
    // missing-part rule, the photo sticker's note restated
    // for a count) — whichever ending below the export took.
    final animatedNote = outcome.animatedStickersMissing > 0
        ? '\n${animatedStickerMissingMessage(outcome.animatedStickersMissing)}'
        : '';
    if (!outcome.saved) {
      setState(() {
        _exporting = false;
        _exportFailed = true;
        _exportMessage =
            'Your video was made, but it could not be saved to the '
            'Gallery:\n${outcome.error}$stickerNote$animatedNote';
      });
      return;
    }
    // Plain-words success: the actual file's name (wave 69 —
    // the cleaned, uniquified name the save really used) and
    // where it went, nothing more.
    setState(() {
      _exporting = false;
      _exportFailed = false;
      _exportMessage =
          'Saved as $displayName — look in the album Movies/Editor'
          '$stickerNote$animatedNote';
    });
    // A first video now exists: the guided first run is done
    // (wave 46) — the step line vanishes for good.
    _markGuidedDone();
  }

  // The shared core of every MAIN export (the single Export
  // button and each job of the export queue): build the ffmpeg
  // command for [project] through [preset] (null = the plain
  // project export), run it — reporting progress into the
  // panel's bar — remember the file for Share / Post to TikTok,
  // write the captions sidecar when the project carries
  // captions, and save the video to the Gallery under
  // [displayName]. The panel's busy/message state is the
  // CALLER's business; this core only renders and reports an
  // outcome (see _MainExportOutcome).
  //
  // With a null preset the command built here is byte-identical
  // to the one the app has always built for the plain export:
  // the view is the project itself with a null canvas override
  // (see _exportViewFor).
  // The placed animated stickers (wave 78) as builder
  // overlays for ONE render of [project]: one overlay per
  // placement whose rendered file is still on the phone,
  // in the placements' own (start-sorted) order, plus the
  // count of placements left out because their files are
  // gone. The missing-part rule, the photo sticker's shape
  // restated for a list: a vanished file never fails the
  // render — the video is made without that sticker, and
  // the MAIN export's callers name the gap in their result
  // line (the drafts and the GIF leave theirs out silently,
  // like the photo sticker's gap there). The existence
  // check is the injected seam, so a test answers it
  // without real files.
  ({List<AnimatedStickerOverlay> overlays, int missing})
      _animatedStickerOverlaysFor(Project project) {
    // The existence check: the screen's own seam (the
    // injected fake in tests, the disk itself otherwise).
    final exists = _fileExists;
    // The overlays that will draw, and the gap count.
    final overlays = <AnimatedStickerOverlay>[];
    var missing = 0;
    for (final sticker in project.animatedStickers) {
      // A placement whose file is gone is counted, not
      // drawn (see the note above).
      if (!exists(sticker.renderPath)) {
        missing++;
        continue;
      }
      // The placement as an overlay: its window, its
      // resolved centre, its size.
      overlays.add(
        AnimatedStickerOverlay(
          filePath: sticker.renderPath,
          startSeconds: sticker.at.inMilliseconds / 1000,
          durationSeconds: sticker.duration.inMilliseconds / 1000,
          centerX: sticker.centerX,
          centerY: sticker.centerY,
          sizePercent: sticker.sizePercent,
        ),
      );
    }
    return (overlays: overlays, missing: missing);
  }

  Future<_MainExportOutcome> _renderMainExport({
    required Project project,
    required ExportPreset? preset,
    required String displayName,
  }) async {
    // The render target: a private temp file only the app can see.
    // It is an intermediate — the Gallery copy is the real delivery.
    final outputPath = '${Directory.systemTemp.path}'
        '/editor_export_${DateTime.now().millisecondsSinceEpoch}.mp4';
    try {
      // The render's view of the project: the preset's deltas
      // folded in, when a preset drives this render (see
      // _exportViewFor — with none, this is the project itself
      // and a null canvas override, byte-identical to always).
      final (viewProject, canvasOverride) =
          _exportViewFor(project, preset);
      // The frame this export renders at: the preset's canvas
      // when it names one, else the project's own.
      final effectiveSize = canvasOverride ?? project.canvasSize();
      // The title and sticker PNGs for this export, drawn at
      // the export’s own width (see _renderOverlays) — plus the
      // photo-sticker gap flag, which rides the outcome to the
      // caller's result line when the sticker's photo is gone.
      final (titleOverlay, stickerOverlay, stickerImageMissing) =
          await _renderOverlays(project, effectiveSize.width);
      // The caption PNGs for this export, drawn at the same
      // width (see _renderCaptions) — an empty list when the
      // project has no captions, which the builder treats
      // exactly like no captions at all.
      final captionOverlays =
          await _renderCaptions(project, effectiveSize.width);
      // The placed animated stickers for this export (wave
      // 78): the overlays whose files survive, and the count
      // of the ones left out — the count rides the outcome
      // to the caller's result line (see
      // _animatedStickerOverlaysFor).
      final animatedStickers = _animatedStickerOverlaysFor(project);
      // Build the ffmpeg argument list for this project.
      final args = _builder.build(
        project: viewProject,
        outputPath: outputPath,
        title: titleOverlay,
        sticker: stickerOverlay,
        // The brand logo, when the project places one and the
        // kit holds its file (see _logoOverlayFor).
        logo: _logoOverlayFor(project),
        // The picture-in-picture overlay, when the project has
        // one and its file is still on the phone (see
        // _mediaOverlayFor).
        overlay: _mediaOverlayFor(project),
        // The captions, drawn over everything (see
        // _renderCaptions).
        captions: captionOverlays,
        // The placed animated stickers, drawn under the
        // captions (see _animatedStickerOverlaysFor).
        animatedStickers: animatedStickers.overlays,
        // The preset's canvas, when it names one.
        canvasSizeOverride: canvasOverride,
      );
      // Run the render, reporting progress into the panel's bar.
      final result = await _runner.run(
        args,
        outputPath: outputPath,
        totalDuration: project.totalDuration,
        onProgress: (p) {
          if (mounted) setState(() => _exportProgress = p);
        },
      );
      // The render itself failed: ffmpeg's real error, and there
      // is no video to save or share.
      if (!result.success) {
        return _MainExportOutcome.renderFailed(result.errorMessage);
      }
      // The video exists. Remember it for the Share and Post to
      // TikTok buttons (the path itself stays invisible — see the
      // field's comment). In a queue run this lands once per
      // successful job, so the buttons end on the LAST
      // successful job's file, as they must.
      _lastExportPath = result.outputPath;
      // The captions sidecar belongs to the LAST successful
      // render: cleared here, then rewritten below when this
      // render carried captions — so the "Share captions
      // (.srt)" button never offers the previous video's file.
      _lastExportSrtPath = null;
      // The captions sidecar: when this export carried captions,
      // the same lines are ALSO written as an .srt file — the
      // subtitle file every player and platform reads — named
      // after the video's own Gallery name ([displayName], the
      // very name the save below uses), so the pair is
      // recognisable side by side. The file waits in the app's
      // temp folder for the "Share captions (.srt)" button; the
      // sidecar belongs to the MAIN video export only (drafts
      // and GIFs draw the captions but write no sidecar). A
      // sidecar that cannot be written never disturbs the
      // export's own outcome — the video was made; the button
      // simply does not appear.
      if (project.captions.hasCaptions) {
        try {
          // The sidecar's name: the video's name with its .mp4
          // ending swapped for .srt.
          final srtName = displayName.toLowerCase().endsWith('.mp4')
              ? '${displayName.substring(0, displayName.length - 4)}.srt'
              : '$displayName.srt';
          // The sidecar's path, beside the other temp renders.
          final srtPath = '${Directory.systemTemp.path}/$srtName';
          // The lines the video itself shows (the model's own
          // export set — same windows, same order).
          final totalSeconds =
              project.totalDuration.inMilliseconds / 1000;
          await File(srtPath).writeAsString(
            buildSrt(project.captions.linesForDuration(totalSeconds)),
          );
          // The button appears for this export (see the field).
          _lastExportSrtPath = srtPath;
        } catch (_) {
          // No sidecar: the export stands; the button hides.
          _lastExportSrtPath = null;
        }
      }
      // Deliver it to the Gallery under the caller's name.
      try {
        await _mediaSaver.saveToGallery(result.outputPath, displayName);
        return _MainExportOutcome.savedOk(
          result.outputPath,
          stickerImageMissing: stickerImageMissing,
          animatedStickersMissing: animatedStickers.missing,
        );
      } catch (e) {
        // The video WAS made but could not reach the Gallery:
        // the real reason, for the caller to phrase.
        return _MainExportOutcome.saveFailed(
          result.outputPath,
          '$e',
          stickerImageMissing: stickerImageMissing,
          animatedStickersMissing: animatedStickers.missing,
        );
      }
    } catch (e) {
      // Building or starting the render failed: real error,
      // plainly, in the same shape as a failed render.
      return _MainExportOutcome.renderFailed('$e');
    }
  }

  // Puts the export UI into its busy state: progress at zero, no
  // stale message, and the Export panel open so the user watches
  // the render where it happens. Every export flow — the main
  // Export and the shelf's draft / GIF / audio-only / single-clip
  // renders — opens this way, so they all report in one place.
  void _beginExportState() {
    setState(() {
      _exporting = true;
      _exportProgress = 0;
      _exportMessage = '';
      _exportFailed = false;
      _openPanel = _ToolPanel.export;
      // A new export replaces the old one — no stale Share or Post
      // to TikTok button pointing at the previous video while this
      // one renders.
      _lastExportPath = null;
      // The old export's captions sidecar goes with it — no
      // "Share captions" button for a video that is being
      // replaced.
      _lastExportSrtPath = null;
    });
  }

  // The refusal every whole-project export flow shares: when
  // every clip is ignored, nothing would render — refuse in plain
  // words in the Export panel (the place every export outcome is
  // reported) instead of starting a doomed render. (The command
  // builder refuses too, as the engine's own guard; this is the
  // user-facing word of the same rule.) The header Export button
  // stays enabled for this case (it only disables when there are
  // no clips at all), so this message is how the refusal reaches
  // the user. Returns true when the refusal was spoken and the
  // caller must stop.
  bool _refuseWhenAllIgnored(Project project) {
    // A project with anything renderable passes through silently.
    if (project.clips.isEmpty ||
        !project.clips.every((clip) => clip.ignored)) {
      return false;
    }
    setState(() {
      _exporting = false;
      _exportFailed = true;
      _exportMessage = 'Nothing to export — every clip is ignored. '
          'Restore a clip first: select it, open Trim, and tap '
          'Restore clip.';
      _openPanel = _ToolPanel.export;
      // No stale Share / Post to TikTok button for an old video.
      _lastExportPath = null;
    });
    return true;
  }

  // The shared tail of the Export shelf's flows (draft, GIF,
  // audio-only, single clip): run [args], then hand the rendered
  // file to [save] — the MediaSaver call that delivers it — and
  // speak the outcome in the Export panel's result box, in the
  // main export's own habits: ffmpeg's REAL error on a failed
  // render, the real reason when the file was made but could not
  // be saved, and [successMessage] when it lands. [madeWhat]
  // names the thing in that middle message ("video", "GIF",
  // "audio file"). [keepForSharing] remembers the file for the
  // Share video / Post to TikTok buttons — true for the renders
  // that ARE videos (draft, single clip), false for the GIF and
  // the audio file, which those buttons must never hand out as
  // if they were videos.
  Future<void> _runShelfRender({
    required List<String> args,
    required String outputPath,
    required Duration progressTotal,
    required Future<void> Function(String renderedPath) save,
    required String successMessage,
    required String madeWhat,
    required bool keepForSharing,
  }) async {
    try {
      // Run the render, reporting progress into the panel's bar.
      final result = await _runner.run(
        args,
        outputPath: outputPath,
        totalDuration: progressTotal,
        onProgress: (p) {
          if (mounted) setState(() => _exportProgress = p);
        },
      );
      if (!mounted) return;
      // The render itself failed: ffmpeg's real error, plainly —
      // and there is no file to save.
      if (!result.success) {
        setState(() {
          _exporting = false;
          _exportFailed = true;
          _exportMessage = 'Export failed:\n${result.errorMessage}';
        });
        return;
      }
      // A video render is remembered for Share / Post to TikTok,
      // exactly like the main export's file (the path itself
      // stays invisible — see the field's comment).
      if (keepForSharing) _lastExportPath = result.outputPath;
      // Deliver the file to its album.
      try {
        await save(result.outputPath);
        if (!mounted) return;
        // Plain-words success: where the file went, nothing more.
        setState(() {
          _exporting = false;
          _exportFailed = false;
          _exportMessage = successMessage;
        });
      } catch (e) {
        // The file WAS made but could not be delivered: say so
        // with the real reason, in red.
        if (!mounted) return;
        setState(() {
          _exporting = false;
          _exportFailed = true;
          _exportMessage =
              'Your $madeWhat was made, but it could not be saved:\n$e';
        });
      }
    } catch (e) {
      // Starting the render failed: real error, plainly.
      if (!mounted) return;
      setState(() {
        _exporting = false;
        _exportFailed = true;
        _exportMessage = 'Export failed:\n$e';
      });
    }
  }

  // The "Export draft" flow (Export panel shelf): the whole
  // project rendered at half size with the fastest encoder
  // settings — for checking and sharing quickly, not the final
  // video. The draft is saved to the same Gallery album as a
  // final export, under a name that says Draft in it, and it IS
  // a video: the Share and Post to TikTok buttons work on it.
  Future<void> _exportDraft() async {
    // The project being drafted (clips + canvas + quality).
    final project = _state.project;
    // Every clip ignored: the shared plain refusal.
    if (_refuseWhenAllIgnored(project)) return;
    // The render target: a private temp file only the app can
    // see — the Gallery copy is the real delivery.
    final outputPath = '${Directory.systemTemp.path}'
        '/editor_draft_${DateTime.now().millisecondsSinceEpoch}.mp4';
    // Busy state + the Export panel, like every export flow.
    _beginExportState();
    try {
      // The render's view of the project: the selected preset's
      // deltas folded in, when one is selected (see _exportView).
      final (viewProject, canvasOverride) = _exportView(project);
      // The draft's frame: half the export's own size — the
      // preset's canvas when it names one, else the project's.
      final draftSize = FfmpegCommandBuilder.draftSizeOf(
        canvasOverride ?? project.canvasSize(),
      );
      // The title and sticker PNGs, drawn at the DRAFT width so
      // they scale with the smaller frame. (The third answer —
      // a photo sticker whose file is gone — simply draws no
      // sticker here: a draft is a check render, and the gap is
      // named by the main export's result line, not a draft's.)
      final (titleOverlay, stickerOverlay, _) =
          await _renderOverlays(project, draftSize.width);
      // The caption PNGs, drawn at the DRAFT width too — a draft
      // is for checking, and the captions are part of what is
      // checked. (No .srt sidecar for a draft: the sidecar
      // belongs to the main export — see _export.)
      final captionOverlays =
          await _renderCaptions(project, draftSize.width);
      // The draft command: the export's own graph, halved + fast.
      final args = _builder.buildDraft(
        project: viewProject,
        outputPath: outputPath,
        title: titleOverlay,
        sticker: stickerOverlay,
        // The brand logo rides the draft too (scaled to the
        // draft's smaller frame by the builder).
        logo: _logoOverlayFor(project),
        // The picture-in-picture overlay rides the draft too.
        overlay: _mediaOverlayFor(project),
        // The captions ride the draft too (see above).
        captions: captionOverlays,
        // The placed animated stickers ride the draft too —
        // they are part of the picture being checked. (A
        // placement whose file is gone is simply left out
        // here, like the photo sticker's gap: the main
        // export's result line names it, not a draft's.)
        animatedStickers:
            _animatedStickerOverlaysFor(project).overlays,
        // The preset's canvas, halved by the builder like the
        // project's own would be.
        canvasSizeOverride: canvasOverride,
      );
      // The Gallery name, resolved before the render (wave
      // 69): the selected preset's pattern names the file —
      // with no preset, the dated Draft name as always — and
      // the shared rules clean it and uniquify it against the
      // album, so a pattern name already sitting there gains
      // a suffix instead of being overwritten.
      final displayName = await _galleryNameFor(
        _presetFileName(
          ExportPresetKind.draft,
          'mp4',
          draftDisplayName,
        ),
        'video',
      );
      // Run it and deliver it (see _runShelfRender).
      await _runShelfRender(
        args: args,
        outputPath: outputPath,
        progressTotal: project.totalDuration,
        madeWhat: 'video',
        keepForSharing: true,
        successMessage:
            'Draft saved to your Gallery — look in the album Movies/Editor',
        save: (path) => _mediaSaver.saveToGallery(path, displayName),
      );
    } catch (e) {
      // Building the command failed: real error, plainly.
      if (!mounted) return;
      setState(() {
        _exporting = false;
        _exportFailed = true;
        _exportMessage = 'Export failed:\n$e';
      });
    }
  }

  // The "Export as GIF" flow (Export panel shelf): the whole
  // project as an animated GIF, saved into the Pictures/Editor
  // album through the image route. A project longer than the
  // GIF cap contributes only its first 20 seconds — the builder
  // enforces it and the panel prints it before export. A GIF is
  // not a video: the Share video / Post to TikTok buttons are
  // never pointed at it.
  Future<void> _exportGif() async {
    // The project being turned into a GIF.
    final project = _state.project;
    // Every clip ignored: the shared plain refusal.
    if (_refuseWhenAllIgnored(project)) return;
    // The render target: a private temp file only the app can
    // see — the Gallery copy is the real delivery.
    final outputPath = '${Directory.systemTemp.path}'
        '/editor_gif_${DateTime.now().millisecondsSinceEpoch}.gif';
    // Busy state + the Export panel, like every export flow.
    _beginExportState();
    try {
      // The render's view of the project: the selected preset's
      // deltas folded in, when one is selected (see _exportView).
      final (viewProject, canvasOverride) = _exportView(project);
      // The title and sticker PNGs at the export's own width —
      // the GIF stage scales the finished picture down itself.
      // The export's own width is the preset's canvas width when
      // it names one, else the project's.
      final (titleOverlay, stickerOverlay, _) = await _renderOverlays(
        project,
        (canvasOverride ?? project.canvasSize()).width,
      );
      // The caption PNGs at the export's own width too — they
      // are part of the picture the GIF is made from. (No .srt
      // sidecar for a GIF: the sidecar belongs to the main
      // export — see _export.)
      final captionOverlays = await _renderCaptions(
        project,
        (canvasOverride ?? project.canvasSize()).width,
      );
      // The GIF command: the export's own graph, palettised.
      final args = _builder.buildGif(
        project: viewProject,
        outputPath: outputPath,
        title: titleOverlay,
        sticker: stickerOverlay,
        // The brand logo rides the GIF too — it is part of the
        // picture the GIF is made from.
        logo: _logoOverlayFor(project),
        // The picture-in-picture overlay rides the GIF too.
        overlay: _mediaOverlayFor(project),
        // The captions ride the GIF too (see above).
        captions: captionOverlays,
        // The placed animated stickers ride the GIF too —
        // an animated sticker in an animated GIF is the
        // most natural pairing there is. (A placement whose
        // file is gone is left out silently, like the photo
        // sticker's gap here.)
        animatedStickers:
            _animatedStickerOverlaysFor(project).overlays,
        // The preset's canvas, when it names one.
        canvasSizeOverride: canvasOverride,
      );
      // Progress is measured against the part that becomes the
      // GIF: the whole video, or its first 20 seconds.
      final total = project.totalDuration;
      final progressTotal = total > FfmpegCommandBuilder.gifMaxDuration
          ? FfmpegCommandBuilder.gifMaxDuration
          : total;
      // The Gallery name, resolved before the render (wave
      // 69): the selected preset's pattern — with no preset,
      // the dated GIF name as always — cleaned and uniquified
      // against the Pictures album by the shared rules.
      final displayName = await _galleryNameFor(
        _presetFileName(
          ExportPresetKind.gif,
          'gif',
          gifDisplayName,
        ),
        'image',
      );
      // Run it and deliver it (see _runShelfRender).
      await _runShelfRender(
        args: args,
        outputPath: outputPath,
        progressTotal: progressTotal,
        madeWhat: 'GIF',
        keepForSharing: false,
        successMessage:
            'GIF saved to your Gallery — look in the album Pictures/Editor',
        save: (path) => _mediaSaver.saveGifToGallery(path, displayName),
      );
    } catch (e) {
      // Building the command failed: real error, plainly.
      if (!mounted) return;
      setState(() {
        _exporting = false;
        _exportFailed = true;
        _exportMessage = 'Export failed:\n$e';
      });
    }
  }

  // The "Save audio only" flow (Export panel shelf): the
  // project's finished soundtrack — music, ducking, envelope and
  // even-out exactly as configured — saved as an .m4a into the
  // Music/Editor album, with no video in the file at all. No
  // overlays are drawn for it: the command sinks the picture, so
  // there is nothing for a title PNG to feed.
  Future<void> _exportAudioOnly() async {
    // The project whose sound is being saved.
    final project = _state.project;
    // Every clip ignored: the shared plain refusal.
    if (_refuseWhenAllIgnored(project)) return;
    // The render target: a private temp file only the app can
    // see — the Music library copy is the real delivery.
    final outputPath = '${Directory.systemTemp.path}'
        '/editor_audio_${DateTime.now().millisecondsSinceEpoch}.m4a';
    // Busy state + the Export panel, like every export flow.
    _beginExportState();
    try {
      // The render's view of the project: the selected preset's
      // deltas folded in, when one is selected (see _exportView)
      // — for the sound, the even-out delta is the one that
      // matters, and it rides in the view.
      final (viewProject, canvasOverride) = _exportView(project);
      // The audio-only command: the export's own audio graph.
      final args = _builder.buildAudioOnly(
        project: viewProject,
        outputPath: outputPath,
        canvasSizeOverride: canvasOverride,
      );
      // The Music name, resolved before the render (wave
      // 69): the selected preset's pattern — with no preset,
      // the dated Audio name as always — cleaned and
      // uniquified against the Music album by the shared rules.
      final displayName = await _galleryNameFor(
        _presetFileName(
          ExportPresetKind.audioOnly,
          'm4a',
          audioDisplayName,
        ),
        'audio',
      );
      // Run it and deliver it (see _runShelfRender).
      await _runShelfRender(
        args: args,
        outputPath: outputPath,
        progressTotal: project.totalDuration,
        madeWhat: 'audio file',
        keepForSharing: false,
        successMessage: 'Audio saved — look in the album Music/Editor',
        save: (path) => _mediaSaver.saveAudioToGallery(path, displayName),
      );
    } catch (e) {
      // Building the command failed: real error, plainly.
      if (!mounted) return;
      setState(() {
        _exporting = false;
        _exportFailed = true;
        _exportMessage = 'Export failed:\n$e';
      });
    }
  }

  // The "Export this clip" flow (Trim panel): the selected clip
  // rendered on its own — its trim, speed, effect and Voice Fix
  // under the project's colour look and canvas — and saved to the
  // Gallery like an export. The render reports in the Export
  // panel, like every export, so progress and the result live in
  // the one place the user already knows. The clip IS a video:
  // the Share and Post to TikTok buttons work on it.
  Future<void> _exportSelectedClip() async {
    // The clip being exported on its own.
    final clip = _state.selectedClip;
    // No selection: nothing to export. (The button only shows
    // for a selected, non-ignored clip — this is the flow's own
    // word of the same rule.)
    if (clip == null) return;
    // The project whose settings dress the clip.
    final project = _state.project;
    // The render target: a private temp file only the app can
    // see — the Gallery copy is the real delivery.
    final outputPath = '${Directory.systemTemp.path}'
        '/editor_clip_${DateTime.now().millisecondsSinceEpoch}.mp4';
    // Busy state + the Export panel, like every export flow.
    _beginExportState();
    try {
      // The single-clip command (see the builder for what rides
      // along and what stays behind).
      final args = _builder.buildSingleClip(
        project: project,
        clip: clip,
        outputPath: outputPath,
      );
      // The Gallery name, resolved before the render (wave
      // 69): the dated Clip name as always, passed through
      // the shared rules — cleaned, and uniquified against
      // the album (two clip exports inside one second would
      // otherwise share one dated name).
      final displayName = await _galleryNameFor(
        clipDisplayName(DateTime.now()),
        'video',
      );
      // Run it and deliver it (see _runShelfRender).
      await _runShelfRender(
        args: args,
        outputPath: outputPath,
        progressTotal: clip.effectiveDuration,
        madeWhat: 'video',
        keepForSharing: true,
        successMessage:
            'Clip saved to your Gallery — look in the album Movies/Editor',
        save: (path) => _mediaSaver.saveToGallery(path, displayName),
      );
    } catch (e) {
      // Building the command failed: real error, plainly.
      if (!mounted) return;
      setState(() {
        _exporting = false;
        _exportFailed = true;
        _exportMessage = 'Export failed:\n$e';
      });
    }
  }

  // The "Share video" flow: hand the last exported file to Android's
  // share chooser (via MediaSaver). A failure is shown as a snackbar
  // with the real reason — the export result box stays untouched.
  Future<void> _shareLastExport() async {
    // The exported file to share (null when there is none).
    final path = _lastExportPath;
    if (path == null) return;
    try {
      // Open the platform share sheet with the video attached.
      await _mediaSaver.shareVideo(path);
    } catch (e) {
      // Sharing failed: say why, briefly, without touching the result.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not share the video: $e')),
      );
    }
  }

  // The "Share captions (.srt)" flow: hand the last export's
  // captions sidecar to Android's share chooser (via MediaSaver's
  // any-file share — the same route "Download my data" uses). A
  // failure is shown as a snackbar with the real reason — the
  // export result box stays untouched, exactly like Share video.
  Future<void> _shareCaptions() async {
    // The sidecar file to share (null when there is none).
    final path = _lastExportSrtPath;
    if (path == null) return;
    try {
      // Open the platform share sheet with the .srt attached.
      await _mediaSaver.shareFile(path);
    } catch (e) {
      // Sharing failed: say why, briefly, without touching the
      // result.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not share the captions: $e')),
      );
    }
  }

  // The "Post to TikTok" flow (sal's order, 2026-11-29): hand the
  // last exported file STRAIGHT to the TikTok app, so the user lands
  // on TikTok's own posting screen with the video attached and
  // finishes the post there — caption and hashtags are confirmed
  // inside TikTok, as TikTok requires of every app. This app never
  // posts anything itself, so success here means only "TikTok
  // opened with your video", never "posted".
  //
  // When no TikTok app is installed (or the hand-over could not be
  // started after all), the flow falls back to the ordinary share
  // sheet and says so in plain words first, so the sheet's arrival
  // is not a surprise.
  Future<void> _postToTikTok() async {
    // The exported file to post (null when there is none).
    final path = _lastExportPath;
    if (path == null) return;
    try {
      // Which TikTok app does this phone have, if any?
      final tiktokPackage = await _mediaSaver.findTikTokPackage();
      if (tiktokPackage != null) {
        // Hand the video to TikTok's own posting screen. True means
        // TikTok opened — the user's post continues inside TikTok,
        // and there is nothing more for this app to say or claim.
        final handedOver =
            await _mediaSaver.shareVideoToPackage(path, tiktokPackage);
        if (handedOver) return;
        // The check said installed but the hand-over could not be
        // started (the app vanished in between): fall through to
        // the share-sheet fallback below.
      }
      if (!mounted) return;
      // No TikTok app to hand to: say plainly why the ordinary
      // share list is about to open, THEN open it — the note comes
      // first so it is read before the list covers the screen.
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'TikTok app not found — pick it from the share list or '
            'install TikTok',
          ),
        ),
      );
      // The ordinary share sheet, exactly like the Share button.
      await _mediaSaver.shareVideo(path);
    } catch (e) {
      // The hand-over (or the fallback) failed: the real reason,
      // briefly — the export result box stays untouched.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not open TikTok: $e')),
      );
    }
  }

  // The Post Generator flow (wave 74): the Post to TikTok
  // button's companion in the Export panel — build a
  // ready-to-post pack (picture card, post words, hashtags)
  // from the finished video's OWN material and let the user
  // edit and save/share it. The material, gathered here:
  //   * the title — the project's title text when it has
  //     one, else the name this project goes by in the
  //     Library, else the exported file's own name;
  //   * the transcript — the project's caption lines when
  //     captions are on (the same lines the export's .srt
  //     sidecar carries), else nothing, and the sheet says
  //     the words then come from the title alone;
  //   * the frame — the first clip's first filmstrip
  //     frame, when one can be read.
  // The pack changes nothing on the project: it is a
  // delivery, not an edit, so there is no undo step.
  Future<void> _openPostGenerator() async {
    // The project as it stands.
    final project = _state.project;
    // The title chain (see above): the typed title first.
    var title = project.title.text.trim();
    if (title.isEmpty) {
      // The Library name this project goes by.
      title = (widget.projectName ?? '').trim();
    }
    if (title.isEmpty) {
      // The exported file's own name, without its ending.
      final fileName = _lastExportPath?.split('/').last ?? '';
      title = fileName.replaceAll(RegExp(r'\.mp4$', caseSensitive: false), '');
    }
    // The transcript: the caption lines the export would
    // carry (worded lines, pinned to the video's length),
    // or nothing when captions are off.
    final captions = project.captions;
    // The video's length in seconds (the templates' measure).
    final durationSeconds = project.totalDuration.inMilliseconds / 1000;
    final transcriptLines = captions.enabled
        ? [
            for (final line
                in captions.linesForDuration(durationSeconds))
              line.text.trim(),
          ]
        : const <String>[];
    // The frame: the first clip's first filmstrip frame,
    // when the timeline has a clip and a frame can be read
    // (the Layout sheet's own gathering, mirrored).
    File? frame;
    if (project.clips.isNotEmpty) {
      try {
        // The extracted frames, oldest first.
        final frames = await _thumbnails.thumbnailsFor(project.clips.first);
        if (frames.isNotEmpty) frame = frames.first;
      } catch (_) {
        // No frame: the card stands on its plain
        // background, and the sheet says so.
        frame = null;
      }
    }
    // The screen may be gone by now.
    if (!mounted) return;
    // The sheet itself: it owns the choices and the edits,
    // and saves/shares through the media hands below.
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => PostGeneratorSheet(
        source: PostSource(
          title: title,
          transcriptLines: transcriptLines,
          durationSeconds: durationSeconds,
        ),
        frameFile: frame,
        renderer: _postImageRenderer,
        // The card's Gallery save: the image route, under
        // the post name (Pictures/Editor, PNG by its name).
        onSaveImage: (image) => _mediaSaver.saveImageToGallery(
          image.path,
          postImageDisplayName(DateTime.now()),
        ),
        // The card's share: the image share route.
        onShareImage: (image) => _mediaSaver.shareImage(image.path),
      ),
    );
  }

  // The Audio panel's "Add music" flow: pick one audio file and
  // store it as the project's background music. The file is only
  // remembered (path + display name) — the export reads it later.
  Future<void> _pickMusic() async {
    // file_picker with the audio type: songs and voice files alike.
    final files = await FilePicker.pickFiles(type: FileType.audio);
    // The user cancelled the picker: nothing to do.
    if (files.isEmpty) return;
    // The one chosen file (single pick — one music track per video).
    final file = files.first;
    // Path of the picked file (null on platforms that stream bytes).
    final path = file.path;
    if (path == null) {
      // No usable file came back: say so plainly instead of storing
      // a music choice the export could never read.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not use ${file.name} as music')),
      );
      return;
    }
    // Store the music on the project (an ordinary undoable edit).
    _state.setMusic(path, file.name);
  }

  // The Audio panel's "Use sound from a video" flow (wave 54):
  // pick one video file and store IT as the project's background
  // music — only its sound plays in the export (the engine reads
  // the music input's audio stream; its picture never appears).
  // The pick is PROBED before anything is stored, the way the
  // Add Video flow probes its picks: a video with no sound to
  // use is refused in plain words and the project keeps whatever
  // music it had. The pick goes through the screen's picker
  // seam (see HomeScreen.musicVideoPicker).
  Future<void> _pickMusicVideo() async {
    // The pick (null when the user cancelled).
    final pick =
        await (widget.musicVideoPicker?.call() ?? _pickMusicVideoFromFiles());
    // Cancelled: nothing to do.
    if (pick == null) return;
    // The picked video's facts, probed before anything is stored.
    final MediaInfo info;
    try {
      info = await _probe.probe(pick.path);
    } catch (e) {
      // The file could not even be read: say so with the real
      // reason (LESSONS rule 3) and store nothing.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not use ${pick.name} as music: $e')),
      );
      return;
    }
    // The screen may be gone by now (it cannot be, but stay safe).
    if (!mounted) return;
    // A video with no audio stream has no sound to give: refuse
    // it plainly and leave the project's music exactly as it was.
    if (!info.hasAudio) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('That video has no sound to use.')),
      );
      return;
    }
    // Store the video as the music (an ordinary undoable edit),
    // marked as a video so the panel words its row "Sound from:".
    _state.setMusic(pick.path, pick.name, fromVideo: true);
  }

  // The platform route behind the music-video picker seam: the
  // system file picker in video mode (the Add Video pick's own
  // type).
  Future<MusicVideoPick?> _pickMusicVideoFromFiles() async {
    // file_picker with the video type: video files only.
    final files = await FilePicker.pickFiles(type: FileType.video);
    // The user cancelled the picker: nothing to do.
    if (files.isEmpty) return null;
    // The one chosen file (single pick — one music track per video).
    final file = files.first;
    // Path of the picked file (null on platforms that stream bytes).
    final path = file.path;
    if (path == null) {
      // No usable file came back: say so plainly instead of
      // storing a music choice the export could never read (the
      // _pickMusic wording, kept the same).
      if (!mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not use ${file.name} as music')),
      );
      return null;
    }
    // The pick: path + display name (the probe runs in the flow).
    return (path: path, name: file.name);
  }

  // The Trim panel's "Replace this clip's video…" flow
  // (wave 57): pick one video file, probe it the way the Add
  // Video flow probes its picks, and swap it in as the
  // selected clip's source — the clip keeps its place and
  // every edit the user made to it (EditorState.
  // replaceClipSource does the swap and the window dealing).
  // A file that cannot be read changes NOTHING and says why,
  // in the import flow's error words. The pick goes through
  // the screen's picker seam (see HomeScreen.
  // replaceClipPicker).
  Future<void> _replaceClipVideo() async {
    // The clip being re-sourced (the panel only shows the
    // button when one is selected, but stay safe).
    final selected = _state.selectedClip;
    if (selected == null) return;
    // The pick (null when the user cancelled).
    final pick = await (widget.replaceClipPicker?.call() ??
        _pickReplacementFromFiles());
    // Cancelled: nothing to do.
    if (pick == null) return;
    // A fresh attempt retires the last swap's outcome line.
    if (mounted) setState(() => _replaceMessage = '');
    // The picked video's facts, probed before anything moves.
    final MediaInfo info;
    try {
      info = await _probe.probe(pick.path);
    } catch (e) {
      // The file could not even be read: say so with the real
      // reason (LESSONS rule 3, the import flow's words) and
      // leave the clip exactly as it was.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not use ${pick.name} for this clip: $e'),
        ),
      );
      return;
    }
    // The screen may be gone by now (it cannot be, but stay safe).
    if (!mounted) return;
    // The swap itself — one undo step; the answer says whether
    // the kept window had to be pulled in to fit.
    final clamped = _state.replaceClipSource(
      selected.id,
      sourcePath: pick.path,
      fileName: pick.name,
      sourceDuration: info.duration,
      sourceWidth: info.width,
      sourceHeight: info.height,
      hasAudio: info.hasAudio,
    );
    // The panel mirrors follow the clip as it now stands: the
    // trim sliders show the (possibly pulled-in) window
    // against the new file, and the Split point slider shows
    // the point the state retired the stored one to (the
    // middle — replaceClipSource retires it like a selection
    // change does).
    final now = _state.selectedClip;
    setState(() {
      _replaceMessage = clamped
          ? 'The new video is shorter, so this clip\u2019s used '
              'part was pulled in to fit.'
          : 'Clip replaced.';
      if (now != null) {
        _trimStartSec = now.trimStart.inMilliseconds / 1000;
        _trimEndSec = now.trimEnd.inMilliseconds / 1000;
        _splitPointSec =
            _state.splitOffsetFor(now).inMilliseconds / 1000;
      }
    });
  }

  // The Trim panel's Layout flow (wave 67): open the setup
  // sheet — the clip's frame with its facecam box standing
  // on it — and, on the sheet's Apply, bake the tall layout
  // and swap the clip onto the baked file. The swap is
  // EditorState.replaceClipSource (the Replace flow's own
  // step), so the bake is ONE undo step and the kept window
  // and every edit ride through; the bake itself runs
  // through the screen's layout service seam.
  Future<void> _openLayoutSheet() async {
    // The clip being laid out (the panel only shows the
    // button when one is selected, but stay safe).
    final selected = _state.selectedClip;
    if (selected == null) return;
    // A fresh attempt retires the last bake's outcome line.
    setState(() => _layoutMessage = '');
    // The frame the sheet draws the box over: the clip's
    // first filmstrip frame. A clip whose frames cannot be
    // extracted still gets its sheet — the box then stands
    // over a plain placeholder at the frame's shape (the
    // timeline's own fallback for a frameless clip).
    File? frame;
    try {
      // The extracted frames, oldest first.
      final frames = await _thumbnails.thumbnailsFor(selected);
      if (frames.isNotEmpty) frame = frames.first;
    } catch (_) {
      // No frame: the placeholder stands (see above).
      frame = null;
    }
    // The screen may be gone by now.
    if (!mounted) return;
    // The setup sheet itself: it owns the box's dragging and
    // calls back with the placed box when the user applies.
    // Drag-to-dismiss is OFF: the sheet's own drag would
    // claim every drag over its content — the box's drag
    // included — before the box ever saw it (proven in the
    // flow tests: with drag on, the box never moves). The
    // sheet rests through Cancel or the back button instead.
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      builder: (sheetContext) => _LayoutSetupSheet(
        clip: selected,
        frameFile: frame,
        onApply: (box) => _applyLayout(selected.id, box),
      ),
    );
  }

  // One Layout bake for the clip [clipId] with the placed
  // [box]: remember the box (its own undo step), bake through
  // the service, and swap the clip onto the baked file (one
  // more undo step — the Replace habit: the settings change
  // and the file swap are two honest steps). Answers null
  // when the bake landed (the sheet then closes), or the
  // failure's plain words (the sheet stays open and shows
  // them, and the panel's outcome line carries them too).
  Future<String?> _applyLayout(String clipId, FacecamBox box) async {
    // The clip as it now stands (it cannot have left the
    // timeline while its own sheet is open, but stay safe).
    final clip = _state.project.clips.where((c) => c.id == clipId);
    if (clip.isEmpty) return 'That clip is no longer on the timeline.';
    // The clip being baked.
    final target = clip.first;
    // Remember the box first: even a refused bake leaves the
    // box where the user placed it, ready for the next try.
    _state.setClipFacecamBox(clipId, box);
    // The busy flag disables the panel's button meanwhile.
    setState(() => _layoutBusy = true);
    try {
      // The bake itself, through the screen's seam.
      final result = await _layoutService.bake(
        sourcePath: target.sourcePath,
        sourceWidth: target.sourceWidth,
        sourceHeight: target.sourceHeight,
        sourceDuration: target.sourceDuration,
        box: box,
      );
      // The screen may be gone by now.
      if (!mounted) return null;
      // The swap — the Replace step: the baked file becomes
      // the clip's source, the kept window pulled in only if
      // the baked file came back shorter than it.
      final clamped = _state.replaceClipSource(
        clipId,
        sourcePath: result.filePath,
        fileName: result.filePath.split('/').last,
        sourceDuration: result.duration,
        sourceWidth: result.width,
        sourceHeight: result.height,
        hasAudio: result.hasAudio,
      );
      // The panel mirrors follow the clip as it now stands
      // (the Replace flow's own mirror step).
      final now = _state.selectedClip;
      setState(() {
        _layoutMessage = clamped
            ? 'Layout made \u2014 the baked video is a touch '
                'shorter, so this clip\u2019s used part was '
                'pulled in to fit.'
            : 'Layout made \u2014 this clip now fills a tall '
                'frame.';
        if (now != null) {
          _trimStartSec = now.trimStart.inMilliseconds / 1000;
          _trimEndSec = now.trimEnd.inMilliseconds / 1000;
          _splitPointSec =
              _state.splitOffsetFor(now).inMilliseconds / 1000;
        }
      });
      // Landed: the sheet closes.
      return null;
    } on LayoutException catch (e) {
      // A named refusal or failure: the panel's line and the
      // sheet both carry its plain words; nothing was swapped.
      if (mounted) setState(() => _layoutMessage = e.message);
      return e.message;
    } catch (e) {
      // Anything else the service throws is still reported in
      // words, never swallowed (LESSONS rule 3).
      if (mounted) setState(() => _layoutMessage = '$e');
      return '$e';
    } finally {
      // The bake is over either way: the button wakes.
      if (mounted) setState(() => _layoutBusy = false);
    }
  }

  // The Trim panel's Person Cutout flow (wave 73): open the
  // setup sheet — the clip's frame, the three backgrounds,
  // and the limits for THIS clip's used window in plain
  // words — and, on the sheet's Make, bake the cutout
  // through the screen's cutout service seam and land the
  // result as a NEW clip right after the original
  // (EditorState.insertClipAfter, one undo step). The
  // original clip is never touched: the bake reads it and
  // writes a new file beside it.
  Future<void> _openCutoutSheet() async {
    // The clip being cut out (the panel only shows the
    // button when one is selected, but stay safe).
    final selected = _state.selectedClip;
    if (selected == null) return;
    // A fresh attempt retires the last bake's outcome line.
    setState(() => _cutoutMessage = '');
    // The frame the sheet's stage shows: the clip's first
    // filmstrip frame (the Layout sheet's own route; a
    // frameless clip gets the sheet's placeholder).
    File? frame;
    try {
      // The extracted frames, oldest first.
      final frames = await _thumbnails.thumbnailsFor(selected);
      if (frames.isNotEmpty) frame = frames.first;
    } catch (_) {
      // No frame: the placeholder stands (see above).
      frame = null;
    }
    // The screen may be gone by now.
    if (!mounted) return;
    // The sheet's words for THIS clip: its used window's
    // length and the rate its outline will be read at (the
    // real numbers from cutout_settings.dart), and the
    // block when the window runs past the spoken limit.
    final window = selected.trimLength;
    final overLimit = !cutoutWindowAllowed(window);
    // The setup sheet itself: it owns the choice, the
    // progress and the Cancel, and calls back to bake.
    // Drag-to-dismiss is OFF, like the Layout sheet: a bake
    // in flight must not be dismissible by accident.
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      builder: (sheetContext) => CutoutSheet(
        frameFile: frame,
        aspect: selected.sourceWidth > 0 && selected.sourceHeight > 0
            ? selected.sourceWidth / selected.sourceHeight
            : 16 / 9,
        introText: 'Keeps the person in this clip and replaces '
            'the background behind them. It runs on this '
            'phone \u2014 nothing is uploaded. A new clip is '
            'added right after this one; this clip is not '
            'changed.',
        limitsText: 'Works on the part of this clip you are '
            'using (${formatClock(window)}), up to 3 minutes '
            'at a time. The outline is '
            'read ${cutoutFrameRateFor(window)} times a '
            'second at up to 720 wide, then stretched back '
            'to the full frame \u2014 edges can shimmer when '
            'the person moves fast.',
        blockedReason: overLimit
            ? 'This clip\u2019s used part is '
                '${formatClock(window)} \u2014 longer than the '
                '3 minutes a cutout works on. Trim the clip '
                'to the part you want first.'
            : null,
        pickBackgroundImage:
            widget.cutoutImagePicker ?? _pickCutoutImageFromFiles,
        onApply: (settings, onProgress, token) =>
            _applyCutout(selected.id, settings, onProgress, token),
        onCancelRun: _cutoutService.cancelCurrentRun,
      ),
    );
  }

  // The platform route behind the Cutout sheet's
  // background-photo pick: the system file picker in image
  // mode (the Sticker pick's twin). Answers the picked
  // photo's path, or null when the user cancelled (or the
  // platform handed back no usable file).
  Future<String?> _pickCutoutImageFromFiles() async {
    // file_picker with the image type.
    final files = await FilePicker.pickFiles(type: FileType.image);
    // The user cancelled the picker: nothing to do.
    if (files.isEmpty) return null;
    // The one chosen file's path (null on platforms that
    // stream bytes — the sheet then simply keeps waiting
    // for a pick, and Make stays disabled).
    return files.first.path;
  }

  // One Person Cutout bake for the clip [clipId] with the
  // sheet's [settings]: bake the clip's used window through
  // the service (its progress and the token ride through),
  // then land the finished file as a new clip after the
  // original. Answers null when the bake landed (the sheet
  // then closes), or the failure's plain words (the sheet
  // stays open and shows them, and the panel's outcome
  // line carries them too). A cancelled bake answers the
  // word 'cancelled', which the sheet reads off its token
  // and closes on; the panel's line says what happened.
  Future<String?> _applyCutout(
    String clipId,
    CutoutSettings settings,
    CutoutProgress onProgress,
    CutoutCancelToken token,
  ) async {
    // The clip as it now stands (it cannot have left the
    // timeline while its own sheet is open, but stay safe).
    final found = _state.project.clips.where((c) => c.id == clipId);
    if (found.isEmpty) return 'That clip is no longer on the timeline.';
    // The clip being baked.
    final target = found.first;
    // The busy flag disables the panel's button meanwhile.
    setState(() => _cutoutBusy = true);
    try {
      // The bake itself, through the screen's seam: it
      // reads the used window's frames, segments each one
      // on the phone, and composites the person over the
      // chosen background into a new file.
      final result = await _cutoutService.cutoutVideo(
        sourcePath: target.sourcePath,
        sourceWidth: target.sourceWidth,
        sourceHeight: target.sourceHeight,
        trimStart: target.trimStart,
        trimEnd: target.trimEnd,
        settings: settings,
        token: token,
        onProgress: onProgress,
      );
      // The screen may be gone by now.
      if (!mounted) return null;
      // The landing: a fresh clip over the baked file — its
      // whole file IS its used window (makeClip's untrimmed
      // start) — inserted right after the original, one
      // undo step, the selection moving onto it.
      final newClip = _state.makeClip(
        sourcePath: result.filePath,
        fileName: result.filePath.split('/').last,
        sourceDuration: result.duration,
        sourceWidth: result.width,
        sourceHeight: result.height,
        hasAudio: result.hasAudio,
      );
      _state.insertClipAfter(clipId, newClip);
      // The panel mirrors follow the clip as it now stands
      // (the Layout flow's mirror step), and the outcome
      // line is the bake's own note, built from its frame
      // counts (kept-original and failed readings spoken
      // together, as cutoutOutcomeNote documents).
      final now = _state.selectedClip;
      setState(() {
        _cutoutMessage = cutoutOutcomeNote(
          framesTotal: result.framesTotal,
          framesWithPerson: result.framesWithPerson,
          framesKeptOriginal:
              result.framesKeptOriginal + result.framesFailed,
        );
        if (now != null) {
          _trimStartSec = now.trimStart.inMilliseconds / 1000;
          _trimEndSec = now.trimEnd.inMilliseconds / 1000;
          _splitPointSec =
              _state.splitOffsetFor(now).inMilliseconds / 1000;
        }
      });
      // Landed: the sheet closes.
      return null;
    } on CutoutCancelled {
      // The user's own stop: the panel's line says so, and
      // the sheet closes on its token (see the header).
      if (mounted) {
        setState(() => _cutoutMessage =
            'Person cutout cancelled \u2014 nothing was changed.');
      }
      return 'cancelled';
    } on CutoutException catch (e) {
      // A named refusal or failure: the panel's line and
      // the sheet both carry its plain words; nothing was
      // added to the timeline.
      if (mounted) setState(() => _cutoutMessage = e.message);
      return e.message;
    } catch (e) {
      // Anything else the service throws is still reported
      // in words, never swallowed (LESSONS rule 3).
      if (mounted) setState(() => _cutoutMessage = '$e');
      return '$e';
    } finally {
      // The bake is over either way: the button wakes.
      if (mounted) setState(() => _cutoutBusy = false);
    }
  }

  // Opens the 3D Photo Scene setup sheet (Trim panel,
  // wave 79) for the selected clip: grab the frame at the
  // used window's start in full size (the scene is built
  // FROM that frame — the probe reads it and the bake
  // films it), hand the sheet the words and limits for
  // THIS clip's window, and — on the sheet's Make — bake
  // the scene through the screen's scene service seam
  // and land the result as a NEW clip right after the
  // original (EditorState.insertClipAfter, one undo
  // step). The original clip is never touched. The
  // grabbed frame is the flow's own scratch: it is
  // deleted once the sheet closes, whatever happened.
  Future<void> _openSceneSheet() async {
    // The clip being filmed (the panel only shows the
    // button when one is selected, but stay safe).
    final selected = _state.selectedClip;
    if (selected == null) return;
    // A fresh attempt retires the last bake's outcome line.
    setState(() => _sceneMessage = '');
    // The frame the scene is built from: the used
    // window's first frame, grabbed full-size through
    // the service. A grab failure stops the flow here,
    // with its words on the panel's line — there is no
    // honest sheet without the frame it films.
    final String framePath;
    try {
      framePath = await _sceneService.grabFrame(
        videoPath: selected.sourcePath,
        at: selected.trimStart,
      );
    } on SceneException catch (e) {
      // The grab's refusal, in its own words.
      if (mounted) setState(() => _sceneMessage = e.message);
      return;
    } catch (e) {
      // Anything else is still reported in words.
      if (mounted) setState(() => _sceneMessage = '$e');
      return;
    }
    // The screen may be gone by now: the frame is scratch
    // either way, so it goes before the flow ends here.
    if (!mounted) {
      try {
        await File(framePath).delete();
      } catch (_) {
        // Already gone: nothing to clean.
      }
      return;
    }
    try {
      // The sheet's words for THIS clip: its used window's
      // length, and the block when the window runs past
      // the spoken limit. The sheet itself owns the
      // choice, the probe, the progress and the Cancel,
      // and calls back to bake. Drag-to-dismiss is OFF,
      // like the Cutout sheet: a bake in flight must not
      // be dismissible by accident.
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        enableDrag: false,
        builder: (sheetContext) => SceneSheet(
          frameFile: File(framePath),
          aspect: selected.sourceWidth > 0 && selected.sourceHeight > 0
              ? selected.sourceWidth / selected.sourceHeight
              : 16 / 9,
          introText: 'Turns this clip\u2019s first frame into a '
              'short film of its own \u2014 a camera moving over '
              'the picture, with depth when a person stands '
              'in it. It runs on this phone \u2014 nothing is '
              'uploaded. A new clip is added right after '
              'this one; this clip is not changed.',
          duration: selected.trimLength,
          photoWidth: selected.sourceWidth,
          photoHeight: selected.sourceHeight,
          blockedReason: sceneDurationAllowed(selected.trimLength)
              ? null
              : 'This clip\u2019s used part is '
                  '${formatClock(selected.trimLength)} \u2014 longer '
                  'than the 1 minute a scene works on. Trim '
                  'the clip to the part you want first.',
          probePerson: () => _sceneService.probePerson(
            imagePath: framePath,
            imageWidth: selected.sourceWidth,
            imageHeight: selected.sourceHeight,
          ),
          onDiscardProbe: _sceneService.discardProbe,
          onApply: (settings, maskPath, onProgress, token) =>
              _applyScene(
            selected.id,
            framePath,
            settings,
            maskPath,
            onProgress,
            token,
          ),
          onCancelRun: _sceneService.cancelCurrentRun,
        ),
      );
    } finally {
      // The grabbed frame is scratch: the bake read what
      // it needed while the sheet stood, so it goes now.
      try {
        await File(framePath).delete();
      } catch (_) {
        // Already gone: nothing to clean.
      }
    }
  }

  // The Make Clips sheet over the selected clip's whole
  // SOURCE video (wave 80): the sheet analyses the
  // video, lists its strongest moments and renders the
  // ticked ones as 9:16 clips; each clip the user adds
  // lands as a NEW timeline clip right after the
  // selected one (one undo step each, the Scene bake's
  // landing), and the outcome line under the section's
  // button says how many were added. The selected clip
  // itself is never changed.
  Future<void> _openDirectClipsSheet() async {
    // The clip whose source video is mined (the panel
    // only shows the button when one is selected, but
    // stay safe).
    final selected = _state.selectedClip;
    if (selected == null) return;
    // A fresh attempt retires the last visit's outcome
    // line, and the panel's own guard goes up while the
    // sheet stands (the Scene habit).
    setState(() {
      _directClipsBusy = true;
      _directClipsMessage = '';
    });
    // How many clips this visit added — the outcome
    // line's count when the sheet closes.
    var added = 0;
    // The made files already landed by THIS visit
    // (wave 82): a clip lands the moment it is made,
    // and its later "Add to project" tap must not land
    // a second copy of the same file.
    final landed = <String>{};
    // Lands one made clip in the timeline: a fresh clip
    // over the made file — its whole file IS its used
    // window — inserted right after the original, one
    // undo step (the Scene bake's landing).
    void landMade(MadeClip made) {
      if (!landed.add(made.filePath)) return;
      final newClip = _state.makeClip(
        sourcePath: made.filePath,
        fileName: made.filePath.split('/').last,
        sourceDuration: made.duration,
        sourceWidth: made.width,
        sourceHeight: made.height,
      );
      _state.insertClipAfter(selected.id, newClip);
      added++;
    }

    try {
      // Drag-to-dismiss is OFF, like the Scene sheet: a
      // render in flight must not be dismissible by
      // accident. The sheet owns the analysis, the list,
      // the render progress and the Cancel.
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        enableDrag: false,
        builder: (sheetContext) => DirectClipsSheet(
          videoName: selected.fileName,
          sourcePath: selected.sourcePath,
          sourceDuration: selected.sourceDuration,
          sourceWidth: selected.sourceWidth,
          sourceHeight: selected.sourceHeight,
          introText: 'Finds this video\u2019s strongest '
              'moments and turns the ones you pick into '
              'short 9:16 clips, each with its title and '
              'captions. It runs on this phone \u2014 nothing '
              'is uploaded. Each clip you add lands as a '
              'new clip right after this one; this clip '
              'is not changed.',
          service: _directClipService,
          sessionStore: _directClipSessionStore,
          // Each finished clip lands in the timeline the
          // moment it is made (wave 82), not only when
          // its row is used: an interruption after the
          // render cannot take a finished clip away.
          onClipMade: landMade,
          useLabel: 'Add to project',
          closeOnUse: false,
          onUseClip: (made) async {
            // Already landed by onClipMade above; this
            // guard keeps the row's tap from inserting a
            // duplicate (landMade ignores a file it has
            // already landed in this visit).
            landMade(made);
          },
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _directClipsBusy = false;
          _directClipsMessage = added > 0
              ? 'Added $added ${added == 1 ? 'clip' : 'clips'} '
                  'after this one.'
              : 'No clips added.';
        });
      }
    }
  }

  // One 3D Photo Scene bake for the clip [clipId] from
  // its grabbed frame [framePath] with the sheet's
  // [settings] and the probe's mask ([maskPath], null
  // when no person stands — the bake consumes it either
  // way): film the frame through the service (its
  // progress and the token ride through), then land the
  // finished file as a new clip after the original.
  // Answers null when the bake landed (the sheet then
  // closes), or the failure's plain words (the sheet
  // stays open and shows them, and the panel's outcome
  // line carries them too). A cancelled bake answers
  // the word 'cancelled', which the sheet reads off its
  // token and closes on; the panel's line says what
  // happened. Mirrors _applyCutout's shape exactly.
  Future<String?> _applyScene(
    String clipId,
    String framePath,
    SceneSettings settings,
    String? maskPath,
    SceneProgress onProgress,
    SceneCancelToken token,
  ) async {
    // The clip as it now stands (it cannot have left the
    // timeline while its own sheet is open, but stay safe).
    final found = _state.project.clips.where((c) => c.id == clipId);
    if (found.isEmpty) return 'That clip is no longer on the timeline.';
    // The clip being baked.
    final target = found.first;
    // The busy flag disables the panel's button meanwhile.
    setState(() => _sceneBusy = true);
    try {
      // The bake itself, through the screen's seam: it
      // films the frame with the chosen camera (and the
      // person layer ahead of the scene when the probe
      // found one) into a new file at the clip's own
      // frame size, over its used window's length.
      final result = await _sceneService.renderScene(
        photoPath: framePath,
        photoWidth: target.sourceWidth,
        photoHeight: target.sourceHeight,
        canvasWidth: target.sourceWidth,
        canvasHeight: target.sourceHeight,
        duration: target.trimLength,
        settings: settings,
        maskPath: maskPath,
        token: token,
        onProgress: onProgress,
      );
      // The screen may be gone by now.
      if (!mounted) return null;
      // The landing: a fresh clip over the baked file —
      // its whole file IS its used window (makeClip's
      // untrimmed start) — inserted right after the
      // original, one undo step, the selection moving
      // onto it. The scene always carries its silent
      // sound track, which the result states itself.
      final newClip = _state.makeClip(
        sourcePath: result.filePath,
        fileName: result.filePath.split('/').last,
        sourceDuration: result.duration,
        sourceWidth: result.width,
        sourceHeight: result.height,
        hasAudio: result.hasAudio,
      );
      _state.insertClipAfter(clipId, newClip);
      // The panel mirrors follow the clip as it now
      // stands (the Cutout flow's mirror step), and the
      // outcome line is the scene's own made line.
      final now = _state.selectedClip;
      setState(() {
        _sceneMessage = sceneOutcomeNote(inEditor: true);
        if (now != null) {
          _trimStartSec = now.trimStart.inMilliseconds / 1000;
          _trimEndSec = now.trimEnd.inMilliseconds / 1000;
          _splitPointSec =
              _state.splitOffsetFor(now).inMilliseconds / 1000;
        }
      });
      // Landed: the sheet closes.
      return null;
    } on SceneCancelled {
      // The user's own stop: the panel's line says so,
      // and the sheet closes on its token (see the header).
      if (mounted) {
        setState(() => _sceneMessage =
            '3D scene cancelled \u2014 nothing was changed.');
      }
      return 'cancelled';
    } on SceneException catch (e) {
      // A named refusal or failure: the panel's line and
      // the sheet both carry its plain words; nothing was
      // added to the timeline.
      if (mounted) setState(() => _sceneMessage = e.message);
      return e.message;
    } catch (e) {
      // Anything else the service throws is still
      // reported in words, never swallowed.
      if (mounted) setState(() => _sceneMessage = '$e');
      return '$e';
    } finally {
      // The bake is over either way: the button wakes.
      if (mounted) setState(() => _sceneBusy = false);
    }
  }

  // The Filters panel's "Save this frame as a photo" flow
  // (wave 58): render the selected clip's current frame —
  // canvas-fitted, graded with the project's look at the
  // export's own intensity reading (the FrameSaveService's
  // composition) — and deliver it into the Gallery's
  // Pictures/Editor album under the dated image name, the
  // photo editor's own road. Saving a frame is NOT an edit:
  // the flow reads the project and the playhead and changes
  // neither (no state call, no undo step). A failure — the
  // render's or the Gallery's — shows its real reason in the
  // outcome line and delivers nothing.
  Future<void> _saveFrameAsPhoto() async {
    // The clip whose frame is saved (the panel only shows
    // the button when one is selected, but stay safe), and
    // the project as it stands at the tap: the render reads
    // THIS value, so an edit landing mid-render cannot
    // change the photo under the user's finger.
    final clip = _state.selectedClip;
    if (clip == null || _savingFrame) return;
    final project = _state.project;
    // Busy on; any earlier outcome line is stale now.
    setState(() {
      _savingFrame = true;
      _frameSaveMessage = '';
    });
    // The frame's position along the clip's played
    // timeline, in export time (see _frameOutputOffsetFor).
    final offset = _frameOutputOffsetFor(clip);
    // The render target: a private temp file only the app
    // can see, the export's own habit — the Gallery copy is
    // the real delivery.
    final outputPath = '${Directory.systemTemp.path}'
        '/editor_frame_${DateTime.now().millisecondsSinceEpoch}.jpg';
    try {
      // The render itself: one ffmpeg run through the
      // frame service.
      final file = await _frameSaver.saveFrame(
        project: project,
        clip: clip,
        outputOffset: offset,
        outputPath: outputPath,
      );
      // Deliver it into the Pictures/Editor album under the
      // dated image name every finished photo gets — passed
      // through the shared naming rules (wave 69): cleaned,
      // and uniquified against the album, so two frames saved
      // inside one second never share one name.
      final displayName = await _galleryNameFor(
        imageDisplayName(DateTime.now()),
        'image',
      );
      await _mediaSaver.saveImageToGallery(file.path, displayName);
      if (!mounted) return;
      setState(() {
        _savingFrame = false;
        _frameSaveMessage = 'Saved to Pictures.';
      });
    } catch (e) {
      // The render failed or the photo could not reach the
      // Gallery: the real reason, plainly — and nothing was
      // delivered either way.
      if (!mounted) return;
      setState(() {
        _savingFrame = false;
        _frameSaveMessage = 'Could not save this frame: $e';
      });
    }
  }

  // The frame the Save-frame flow saves, as a position along
  // [clip]'s played timeline in EXPORT time — the clock the
  // preview's transport bar speaks (see _buildPlayerStack).
  //
  // With a live player standing for this clip, the position
  // is the playhead's own: the player's source position
  // converted by the bar's exact conversion (source position
  // minus the window's start, divided by the clip's speed,
  // pinned inside the moving part) — so the saved frame is
  // the frame the preview is showing, at the moment the bar
  // names. (The bar reads the parked constant speed, so for
  // a speed-curve clip this is the bar's reading of the
  // playhead, the preview's standing approximation; the
  // frame service then maps the offset through the model's
  // own curve machinery.)
  //
  // With no live player for the clip (it never initialised —
  // an unreadable file, or a test), the honest fallback is
  // the clip's MIDDLE frame: the middle of its moving part.
  Duration _frameOutputOffsetFor(Clip clip) {
    // The live player, when one stands for this very clip.
    final player = _player;
    if (player != null &&
        player.value.isInitialized &&
        _playerClipId == clip.id) {
      // The transport bar's conversion, verbatim.
      var elapsed = Duration(
        microseconds:
            ((player.value.position - clip.trimStart).inMicroseconds /
                    clip.speed)
                .round(),
      );
      // Pinned inside the moving part, like the bar's.
      if (elapsed < Duration.zero) elapsed = Duration.zero;
      if (elapsed > clip.playedDuration) elapsed = clip.playedDuration;
      return elapsed;
    }
    // No live player: the middle of the moving part.
    return clip.playedDuration ~/ 2;
  }

  // The platform route behind the replace picker seam: the
  // system file picker in video mode (the Add Video pick's
  // own type).
  Future<ReplaceClipPick?> _pickReplacementFromFiles() async {
    // file_picker with the video type: video files only.
    final files = await FilePicker.pickFiles(type: FileType.video);
    // The user cancelled the picker: nothing to do.
    if (files.isEmpty) return null;
    // The one chosen file (single pick — one source per clip).
    final file = files.first;
    // Path of the picked file (null on platforms that stream bytes).
    final path = file.path;
    if (path == null) {
      // No usable file came back: say so plainly instead of
      // swapping in a source the export could never read (the
      // _pickMusic wording, kept the same).
      if (!mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not use ${file.name} for this clip')),
      );
      return null;
    }
    // The pick: path + display name (the probe runs in the flow).
    return (path: path, name: file.name);
  }

  // The identity of one silence scan: the clip id plus both trim
  // ends (the timeline card's key habit). A scan's list belongs to
  // ONE exact trim window; if the clip is re-trimmed afterwards
  // the key stops matching and the panel retires the list instead
  // of offering to cut ranges that no longer line up.
  String _silenceKeyFor(Clip clip) =>
      '${clip.id}|${clip.trimStart.inMicroseconds}|'
      '${clip.trimEnd.inMicroseconds}';

  // The Cut Silences "Find silences" flow: listen to the selected
  // clip's trimmed window and LIST what is found. Nothing is cut
  // here — the list waits in the panel for the user's ticks and
  // the Cut button (the feature's design law: the detector
  // proposes, the user disposes).
  Future<void> _findSilences() async {
    // The clip to listen to (the panel only shows the button when
    // one is selected and eligible, but stay safe).
    final selected = _state.selectedClip;
    if (selected == null) return;
    // Busy on; any earlier outcome line is stale now.
    setState(() {
      _findingSilences = true;
      _silenceMessage = '';
    });
    try {
      // Listen to exactly the used window of the clip's file.
      final ranges = await _silenceFinder.find(
        selected.sourcePath,
        start: selected.trimStart,
        duration: selected.trimLength,
      );
      // The screen may be gone by now.
      if (!mounted) return;
      setState(() {
        _findingSilences = false;
        // The list, the window it belongs to, and every row
        // ticked — the user unticks what they want to KEEP.
        _foundSilences = ranges;
        _foundSilencesKey = _silenceKeyFor(selected);
        _tickedSilences = {for (var i = 0; i < ranges.length; i++) i};
        // An empty list is an outcome too, said in plain words.
        _silenceMessage =
            ranges.isEmpty ? 'No silences found in this clip.' : '';
      });
    } catch (e) {
      // Listening failed: the real reason, briefly (a snackbar,
      // like the import flow's failures) — the section itself
      // keeps no stale list.
      if (!mounted) return;
      setState(() => _findingSilences = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not listen to this clip: $e')),
      );
    }
  }

  // The Cut Silences "Cut the ticked ones" flow: hand the ticked
  // ranges to the state, which splits the clip and ignores the
  // silent pieces in ONE undo step, then report the outcome in
  // the panel's own words. The list is retired either way — the
  // clip it described no longer exists in that shape.
  void _cutTickedSilences() {
    // The clip and the list it belongs to (the panel only shows
    // the button when both are live, but stay safe).
    final selected = _state.selectedClip;
    final found = _foundSilences;
    if (selected == null || found == null) return;
    // The ticked ranges, in list order.
    final ticked = [
      for (var i = 0; i < found.length; i++)
        if (_tickedSilences.contains(i)) found[i],
    ];
    if (ticked.isEmpty) {
      // Nothing ticked: say so instead of silently doing nothing.
      setState(() {
        _silenceMessage = 'Tick at least one silence to cut it.';
      });
      return;
    }
    // The cut itself — one undo step for the whole operation.
    final result = _state.cutSilences(selected.id, ticked);
    setState(() {
      // The list described the clip as it was; it is retired.
      _foundSilences = null;
      _foundSilencesKey = '';
      _tickedSilences = {};
      // The outcome in plain words: what was cut, and what was
      // too small to cut and stays as it is.
      final cutPart = result.cut == 0
          ? 'Nothing cut'
          : 'Cut ${result.cut} silence${result.cut == 1 ? '' : 's'}';
      _silenceMessage = result.tooSmall == 0
          ? cutPart
          : '$cutPart · ${result.tooSmall} piece'
              '${result.tooSmall == 1 ? '' : 's'} too small to cut, '
              'left as is';
    });
  }

  // The identity of one loud-moments scan: the same clip +
  // trim-window identity the silence scan uses (see
  // _silenceKeyFor) — a moment list belongs to ONE exact trim
  // window, and the key stops matching the moment that window
  // moves, so the panel retires the list instead of offering
  // to trim to moments that no longer line up.
  String _momentKeyFor(Clip clip) => _silenceKeyFor(clip);

  // The Perfect Cuts flow (wave 75): opens the review sheet
  // over the Audio panel for the selected clip. The evidence
  // is gathered here: the sheet runs the silence scan itself
  // (through the screen's listener seam), and the clip's
  // caption transcript is read from the project's own
  // caption lines standing inside the clip's window —
  // converted to window-relative segments by the review's
  // pure reader. No captions standing in the window (or
  // captions switched off) hands the sheet a null
  // transcript: it then says plainly that repetitions and
  // unfinished tries need captions, and its Make auto
  // captions answer reopens THIS flow as the Auto Captions
  // sheet — the route, never a silent skip.
  Future<void> _openPerfectCuts() async {
    // The clip to review (the panel only shows the button
    // when one is selected and eligible, but stay safe).
    final selected = _state.selectedClip;
    if (selected == null) return;
    // Where the clip's window stands on the timeline: the
    // caption lines speak timeline seconds, the review
    // speaks window seconds (the Auto Captions reader).
    final timelineStart = clipTimelineStart(_state.project, selected);
    if (timelineStart == null) return;
    // The transcript: the worded caption lines standing
    // inside this clip's window, as timed segments — or
    // null when there are none to read.
    final captions = _state.project.captions;
    final segments = captions.enabled
        ? transcriptSegmentsInWindow(
            lines: captions.lines,
            windowStart: timelineStart,
            windowLength: selected.trimLength,
          )
        : const <RecognizedSegment>[];
    // The sheet itself: it owns the review — the scan, the
    // threshold, the ticks, the before/after — and applies
    // through the state's own hand. Drag-to-dismiss is off
    // while a scan could be running (the Auto Captions
    // sheet's lesson): the sheet rests through its own
    // buttons.
    final answer = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      builder: (sheetContext) => PerfectCutsSheet(
        clipName: selected.fileName,
        sourcePath: selected.sourcePath,
        windowStart: selected.trimStart,
        windowLength: selected.trimLength,
        silenceFinder: _silenceFinder,
        transcriptSegments: segments.isEmpty ? null : segments,
        onApply: (removals) =>
            _state.applyPerfectCuts(selected.id, removals),
      ),
    );
    // The screen may be gone by now.
    if (!mounted) return;
    // The captions route: the sheet closed asking for
    // captions — open the Auto Captions sheet, whose own
    // flow takes it from there.
    if (answer == perfectCutsMakeCaptions) {
      await _openAutoCaptions();
      return;
    }
    // A landed apply answers its counts: the section's
    // outcome line carries them, in the Cut Silences
    // words' shape.
    if (answer is ({int cut, int tooSmall})) {
      setState(() {
        final cutPart = answer.cut == 0
            ? 'Nothing cut'
            : 'Cut ${answer.cut} suggested '
                'cut${answer.cut == 1 ? '' : 's'}';
        _perfectCutsMessage = answer.tooSmall == 0
            ? cutPart
            : '$cutPart · ${answer.tooSmall} piece'
                '${answer.tooSmall == 1 ? '' : 's'} too small to '
                'cut, left as is';
      });
    }
  }

  // The Auto SFX flow (wave 76): opens the review sheet
  // over the Audio panel for the WHOLE project. The
  // evidence is gathered here: the clip boundaries off
  // the timeline, the caption transcript read from the
  // project's own caption lines over the whole timeline
  // (the Perfect Cuts reader with its window opened to
  // the project — no captions hands the sheet a null
  // transcript, and its Make auto captions answer
  // reopens THIS flow as the Auto Captions sheet), and
  // the list of clips the sheet may listen to for loud
  // moments — only clips the listening gates pass
  // (sound, plain 1x speed, no speed curve, not
  // backwards: a measured second must be a timeline
  // second). Clips with sound that the gates skip are
  // counted and handed in, so the sheet can say how
  // many were not listened to instead of passing over
  // them.
  Future<void> _openAutoSfx() async {
    // The project as it stands: every input below is
    // read from this one snapshot.
    final project = _state.project;
    // The boundaries: every non-ignored clip after the
    // first, by where it starts on the timeline (an
    // ignored clip has no start and makes no cut).
    final boundaries = <AutoSfxBoundary>[];
    // The listening list, and the count of sounding
    // clips the gates skip.
    final loudnessAsks = <AutoSfxLoudnessAsk>[];
    var skippedLoudClips = 0;
    for (final clip in project.clips) {
      // Ignored clips are out of the export: no cut, no
      // listening.
      if (clip.ignored) continue;
      // Where this clip's window stands on the timeline.
      final timelineStart = clipTimelineStart(project, clip);
      if (timelineStart == null) continue;
      // A clip standing after the project's start makes
      // a boundary at its start.
      if (timelineStart > Duration.zero) {
        boundaries.add(
          AutoSfxBoundary(
            timelineStart: timelineStart,
            clipName: clip.fileName,
          ),
        );
      }
      // A clip with no sound has no loud moment to find
      // (and is not a gate skip — there is nothing to
      // listen to).
      if (!clip.hasAudio) continue;
      // The listening gates: the measured seconds must
      // map onto the timeline one for one.
      if (clip.speed != 1.0 ||
          clip.speedCurve != SpeedCurve.none ||
          clip.reversed) {
        skippedLoudClips++;
        continue;
      }
      loudnessAsks.add(
        AutoSfxLoudnessAsk(
          clipName: clip.fileName,
          sourcePath: clip.sourcePath,
          windowStart: clip.trimStart,
          windowLength: clip.trimLength,
          timelineStart: timelineStart,
        ),
      );
    }
    // The transcript: the worded caption lines over the
    // whole timeline, as timed segments — or null when
    // there are none to read.
    final captions = project.captions;
    final segments = captions.enabled
        ? transcriptSegmentsInWindow(
            lines: captions.lines,
            windowStart: Duration.zero,
            windowLength: project.totalDuration,
          )
        : const <RecognizedSegment>[];
    // The sheet itself: it owns the review — the
    // listening, the list, the ticks, the making — and
    // places through the state's own hand. Drag-to-
    // dismiss is off while listening or making could be
    // running (the Perfect Cuts sheet's lesson).
    final answer = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      builder: (sheetContext) => AutoSfxSheet(
        totalDuration: project.totalDuration,
        boundaries: boundaries,
        transcriptSegments: segments.isEmpty ? null : segments,
        loudnessAsks: loudnessAsks,
        skippedLoudClips: skippedLoudClips,
        existingSoundStarts: [
          for (final sound in project.sounds) sound.at,
        ],
        momentFinder: _momentFinder,
        sfxService: _sfxService,
        onPlace: (entries) => _state.addSounds(entries),
      ),
    );
    // The screen may be gone by now.
    if (!mounted) return;
    // The captions route: the sheet closed asking for
    // captions — open the Auto Captions sheet, whose own
    // flow takes it from there.
    if (answer == autoSfxMakeCaptions) {
      await _openAutoCaptions();
      return;
    }
    // A landed placement answers its counts: the
    // section's outcome line carries them.
    if (answer is ({int placed, int failed})) {
      setState(() {
        final placedPart = answer.placed == 0
            ? 'No sounds were placed'
            : 'Placed ${answer.placed} '
                'sound${answer.placed == 1 ? '' : 's'}';
        _autoSfxMessage = answer.failed == 0
            ? placedPart
            : '$placedPart · ${answer.failed} '
                'could not be made';
      });
    }
  }

  // The Loud moments "Find loud moments" flow: measure the
  // selected clip's used window second by second, then pick
  // the peaks over the clip's own usual loudness (the pure
  // picker in engine/moment_finder.dart). Nothing is trimmed
  // here — the list waits in the panel for the user's tap
  // (the feature's design law: the detector proposes, the
  // user disposes).
  Future<void> _findLoudMoments() async {
    // The clip to listen to (the panel only shows the button
    // when one is selected and eligible, but stay safe).
    final selected = _state.selectedClip;
    if (selected == null) return;
    // Busy on; any earlier outcome line is stale now.
    setState(() {
      _findingMoments = true;
      _momentMessage = '';
    });
    try {
      // Measure exactly the used window of the clip's file.
      final series = await _momentFinder.measure(
        selected.sourcePath,
        start: selected.trimStart,
        duration: selected.trimLength,
      );
      // The screen may be gone by now.
      if (!mounted) return;
      // The peaks over the clip's own usual loudness.
      final moments = findLoudMoments(
        series,
        window: selected.trimLength,
      );
      setState(() {
        _findingMoments = false;
        // The list, and the window it belongs to.
        _foundMoments = moments;
        _foundMomentsKey = _momentKeyFor(selected);
        // An empty list is an outcome too, said in plain words.
        _momentMessage =
            moments.isEmpty ? 'No loud moments found in this clip.' : '';
      });
    } catch (e) {
      // Listening failed: the real reason, briefly (a snackbar,
      // like the Cut Silences flow's failures) — the section
      // itself keeps no stale list.
      if (!mounted) return;
      setState(() => _findingMoments = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not listen to this clip: $e')),
      );
    }
  }

  // The Loud moments row tap: set the clip's trim to the
  // tapped moment. The moment is window-relative and the trim
  // is source time, so the clip's current trim start shifts
  // both ends. ONE EditorState.setTrim call — one undo step
  // for the whole trim, and one Undo brings the old trim
  // back. The list is retired either way: the window it
  // described has just been replaced by the moment itself.
  void _applyLoudMoment(LoudMoment moment) {
    // The clip the list belongs to (the panel only shows the
    // rows when it is live, but stay safe).
    final selected = _state.selectedClip;
    if (selected == null) return;
    // The trim itself — one undo step.
    _state.setTrim(
      selected.id,
      trimStart: selected.trimStart + moment.start,
      trimEnd: selected.trimStart + moment.end,
    );
    setState(() {
      // The list described the clip as it was; it is retired.
      _foundMoments = null;
      _foundMomentsKey = '';
      // The outcome in plain words.
      _momentMessage = 'Trim set to the loud moment.';
    });
  }

  // The Noise Fix "Measure the noise" flow (step 1): listen to
  // the selected clip's trimmed window, take the quietest
  // half-second's level, and store it on the clip's fix (ONE
  // undo step, through EditorState.setAudioFix). Measuring
  // alone changes no sound — the dose is what the stored floor
  // then guides (the two-step design law, Audacity's shape).
  Future<void> _measureNoise() async {
    // The clip to listen to (the panel only shows the button
    // when one is selected and eligible, but stay safe).
    final selected = _state.selectedClip;
    if (selected == null) return;
    // Busy on; any earlier outcome line is stale now.
    setState(() {
      _measuringNoise = true;
      _noiseMessage = '';
    });
    try {
      // Listen to exactly the used window of the clip's file
      // (source time: the trim start for the trim's length).
      final floor = await _noiseFloorMeasurer.measure(
        selected.sourcePath,
        start: selected.trimStart,
        duration: selected.trimLength,
      );
      // The screen may be gone by now.
      if (!mounted) return;
      // Store the floor on the clip's CURRENT fix (re-read: the
      // user may have touched another control while listening)
      // — one undo step for the measurement.
      final index =
          _state.project.clips.indexWhere((c) => c.id == selected.id);
      if (index >= 0) {
        _state.setAudioFix(
          selected.id,
          _state.project.clips[index].audioFix
              .copyWith(noiseFloorDb: floor),
        );
      }
      setState(() => _measuringNoise = false);
    } catch (e) {
      // Listening failed: the real reason, briefly (a snackbar,
      // like the Cut Silences flow's failures).
      if (!mounted) return;
      setState(() => _measuringNoise = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not listen to this clip: $e')),
      );
    }
  }

  // The Noise Fix "Hear what's removed" flow: render a few
  // seconds of ONLY the noise the fix removes (the filter's own
  // noise output — engine/noise_residual.dart) and hand the
  // file to the share sheet, where the user can open it in a
  // player and hear the hiss on its own. At dose 0 nothing is
  // removed, and the flow says so instead of rendering silence.
  Future<void> _hearRemovedNoise() async {
    // The clip and its fix (the panel only shows the button
    // when a clip is selected and eligible, but stay safe).
    final selected = _state.selectedClip;
    if (selected == null) return;
    // The dose gate, in plain words: at zero there is no
    // removed noise to hear.
    if (selected.audioFix.noiseAmount <= 0) {
      setState(() {
        _noiseMessage = 'Set an Amount above zero first — at '
            'zero, nothing is removed.';
      });
      return;
    }
    // Busy on; any earlier outcome line is stale now.
    setState(() {
      _renderingRemovedNoise = true;
      _noiseMessage = '';
    });
    try {
      // Render the removed noise (at most five seconds from
      // the trim start) into the app's cache folder.
      final path =
          await _noiseResidualService.renderRemovedNoise(selected);
      // The screen may be gone by now.
      if (!mounted) return;
      setState(() => _renderingRemovedNoise = false);
      try {
        // Hand the file to the share sheet: the user opens it
        // in a player from there and hears the removed hiss.
        await _mediaSaver.shareFile(path);
        setState(() {
          _noiseMessage = 'Made a short clip of just the '
              'removed noise — open it from the share sheet to '
              'listen.';
        });
      } on MediaSaveException catch (e) {
        // The clip was made; only the hand-off failed. Say both
        // halves plainly, with the platform's real reason.
        setState(() {
          _noiseMessage = 'The removed-noise clip was made, but '
              'the share sheet could not open: ${e.message}';
        });
      }
    } catch (e) {
      // The render failed: the real reason, briefly (a
      // snackbar, like the section's other failure).
      if (!mounted) return;
      setState(() => _renderingRemovedNoise = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not make the removed-noise clip: $e'),
        ),
      );
    }
  }

  // The sound check's "Check the sound" flow (Quality panel):
  // render the project's REAL export graph to a temporary WAV
  // (the builder's measure command — same inputs, same graph,
  // the even-out stage included when it is on), let the analyser
  // read that render, and print its three lines. The check is
  // information only: it never blocks an export, and every failure
  // lands here as a plain message carrying the real reason.
  Future<void> _checkSound() async {
    // The project to measure, exactly as it stands.
    final project = _state.project;
    // Nothing to measure yet: say so instead of starting a
    // doomed render (the button is disabled in this state too —
    // this is the flow's own word of the same rule).
    if (project.isEmpty) {
      setState(() {
        _measureMessage =
            'Add a clip first — there is no sound to check yet.';
      });
      return;
    }
    // Every clip ignored: the export graph would be empty. The
    // builder refuses too; this is the panel's plainer word.
    if (project.clips.every((clip) => clip.ignored)) {
      setState(() {
        _measureMessage = 'Nothing to measure — every clip is '
            'ignored. Restore a clip first.';
      });
      return;
    }
    // Busy on; an earlier answer is being replaced, not kept.
    setState(() {
      _measuring = true;
      _measureMessage = '';
      _measuredLevels = null;
    });
    // The measure render's home: a private temp WAV, deleted
    // when the check is done — it is an intermediate, never a
    // delivery.
    final wavPath = '${Directory.systemTemp.path}'
        '/editor_measure_${DateTime.now().millisecondsSinceEpoch}.wav';
    try {
      // The render's view of the project: the selected preset's
      // deltas folded in, when one is selected (see _exportView)
      // — the check measures the export the user is about to
      // make, preset-applied when a preset is selected, through
      // the builder's own measure path (no second graph).
      final (viewProject, canvasOverride) = _exportView(project);
      // The measure command: the export's own graph, audio only.
      final args = _builder.buildAudioMeasure(
        project: viewProject,
        outputPath: wavPath,
        // The export's overlays ride along so the measured graph
        // is the exported one (their pictures are sunk; only the
        // sound is measured).
        logo: _logoOverlayFor(project),
        overlay: _mediaOverlayFor(project),
        // The preset's canvas, when it names one.
        canvasSizeOverride: canvasOverride,
      );
      // Render the graph's finished audio to the WAV.
      final result = await _runner.run(
        args,
        outputPath: wavPath,
        totalDuration: project.totalDuration,
      );
      if (!mounted) return;
      // The render failed: ffmpeg's real error, plainly.
      if (!result.success) {
        setState(() {
          _measuring = false;
          _measureMessage =
              'Could not check the sound:\n${result.errorMessage}';
        });
        return;
      }
      // Measure the render (loudness, true peak, quietest level).
      final levels = await _soundAnalyser.analyse(wavPath);
      if (!mounted) return;
      setState(() {
        _measuring = false;
        _measuredLevels = levels;
        // Remember WHICH project these numbers describe, so a
        // later edit can retire them (see _syncWithState).
        _measuredProject = project;
        // And WITH which preset selection they were measured,
        // so a selection change retires them the same way.
        _measuredPresetId = _selectedPreset?.id;
      });
    } catch (e) {
      // Building or measuring failed: the real reason, plainly.
      if (!mounted) return;
      setState(() {
        _measuring = false;
        _measureMessage = 'Could not check the sound:\n$e';
      });
    } finally {
      // The WAV was an intermediate — remove it. Best effort: a
      // leftover temp file is untidy, never an error worth
      // showing.
      try {
        await File(wavPath).delete();
      } catch (_) {
        // Already gone, or never written: nothing to clean.
      }
    }
  }

  // The Filters panel's "Add LUT" flow: pick one .cube file, copy
  // it into the app's own storage (the picked path itself may live
  // in a cache that vanishes — the project must never point at it),
  // and load the stored copy as the project's grade. Loading a LUT
  // replaces the preset in the grade slot, exactly as choosing a
  // preset later replaces the LUT (see EditorState.setFilterLut).
  Future<void> _pickLut() async {
    // file_picker with the custom type pinned to .cube files —
    // the only LUT format the export's lut3d reads.
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['cube'],
    );
    // The user cancelled the picker: nothing to do.
    if (files.isEmpty) return;
    // The one chosen file (single pick — one grade per project).
    final file = files.first;
    // Path of the picked file (null on platforms that stream bytes).
    final path = file.path;
    if (path == null) {
      // No usable file came back: say so plainly instead of storing
      // a LUT choice the export could never read.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not use ${file.name} as a LUT')),
      );
      return;
    }
    try {
      // Copy the file into the app's own storage; the project
      // keeps the STORED path, never the picker's.
      final storedPath = await _lutStore.importLut(path, file.name);
      // The screen may be gone by now (it cannot be, but stay safe).
      if (!mounted) return;
      // Load the LUT on the project (an ordinary undoable edit).
      _state.setFilterLut(storedPath, file.name);
    } catch (e) {
      // The copy failed: show the real reason (LESSONS.md rule 3).
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not add the LUT: $e')),
      );
    }
  }

  // Loads the My Brand kit from the store into the panel's
  // state. Fire-and-forget from the callers: a failed read
  // leaves the kit as it was rather than disturbing the editing.
  Future<void> _loadBrandKit() async {
    try {
      // The kit as stored.
      final kit = await _brandStore.load();
      // A disposed screen keeps nothing.
      if (!mounted) return;
      setState(() => _brandKit = kit);
    } catch (_) {
      // A kit that will not read is an empty kit on screen; the
      // editing itself is never disturbed by it.
    }
    // The kit has had its chance to land: run the open-time
    // missing-files check (wave 44). It needs the kit's logo
    // path, which only this load can know; the check itself
    // runs once per open, however often the kit is re-read
    // afterwards (see _openFilesChecked).
    _checkOpenFilesOnce();
  }

  // The open-time missing-files check (wave 44): looks for
  // every file this project references (engine/
  // project_files_check.dart) and, when any are gone, stands
  // the notice under the status line naming them — "Some files
  // this project uses could not be found: Music, Clip 3. …".
  // Runs ONCE per open, from the brand kit's first landing
  // (the logo's file is the kit's, so the check waits for it).
  // The check only READS the project: nothing is removed,
  // replaced or repaired here — a missing part is named, and
  // each feature's export-time handling of a gone file stays
  // exactly as it was.
  void _checkOpenFilesOnce() {
    // One run per open, whatever re-reads the kit later.
    if (_openFilesChecked) return;
    _openFilesChecked = true;
    // A disposed screen keeps nothing.
    if (!mounted) return;
    // The files this project points at that are not there.
    final missing = missingProjectFiles(
      _state.project,
      brandLogoPath: _brandKit.logoPath,
      fileExists: _fileExists,
    );
    // Everything found: no notice, nothing to say.
    if (missing.isEmpty) return;
    // Stand the notice: the gaps named in the check's order,
    // then the standing promise — the project still opens, and
    // exports leave the missing parts out where they can.
    setState(() {
      _missingFilesNotice =
          'Some files this project uses could not be found: '
          '${missing.map((ref) => ref.label).join(', ')}. '
          'The project still opens — exports will leave those '
          'parts out where they can.';
    });
  }

  // Loads the user's tool-line arrangement into the screen's
  // state (wave 41). Called from initState and again when the
  // user comes back from Settings, so an arrangement changed
  // in there is in the line at once. Fire-and-forget from the
  // callers: a failed read leaves the line as it was rather
  // than disturbing the editing (the _loadBrandKit habit —
  // the catch matters: the store's future must never escape
  // unhandled).
  Future<void> _loadToolLine() async {
    try {
      // The saved layout (the default when none was saved).
      final layout = await _toolLineStore.load();
      // A disposed screen keeps nothing.
      if (!mounted) return;
      setState(() => _toolLine = layout);
    } catch (_) {
      // A layout that will not read is the default line on
      // screen; the editing itself is never disturbed by it.
    }
  }

  // Loads the first-video guidance state (wave 46): how many
  // projects the library holds, and whether a first export
  // has already happened (the persisted 'guided.done' flag).
  // Fire-and-forget from initState, in the _loadToolLine
  // habit: a failed read leaves the guidance OFF rather than
  // disturbing the editing — guidance is a kindness, never a
  // blocker (and behind a screen with no store of its own the
  // platform store's refusal lands here and is swallowed the
  // same way).
  Future<void> _loadGuideState() async {
    try {
      // The library's project count: the guidance speaks only
      // while the open project is the user's ONLY project.
      final count = (await _projectLibrary.list()).length;
      // The done flag: '1' once a first export has landed.
      final done = await _kv.getString('guided.done');
      // A disposed screen keeps nothing.
      if (!mounted) return;
      setState(() {
        _guideOnlyProject = count == 1;
        _guidedDone = done == '1';
      });
    } catch (_) {
      // A state that will not read is no guidance; the editing
      // itself is never disturbed by it.
    }
  }

  // Marks the guided first run done (wave 46): called when a
  // main export first SAVES — from that moment the step line
  // vanishes, for this open (the in-memory flag) and for
  // every later one (the persisted 'guided.done'). Calling it
  // when the run is already done is a no-op.
  void _markGuidedDone() {
    // Already done: nothing to mark.
    if (_guidedDone) return;
    setState(() => _guidedDone = true);
    unawaited(_persistGuidedDone());
  }

  // Persists the 'guided.done' flag (wave 46), guarded: a
  // store that refuses the write must never disturb the
  // export that just succeeded — the flag is bookkeeping,
  // and the in-memory copy has already ended the guidance
  // for this open.
  Future<void> _persistGuidedDone() async {
    try {
      await _kv.setString('guided.done', '1');
    } catch (_) {
      // Deliberately silent: see above.
    }
  }

  // Opens this project's Takes (wave 48): the screen is handed
  // the library and the project's id (its takes live beside its
  // slot), a reader for the LIVE project (what a take keeps is
  // the project as it stands on the timeline, not whatever the
  // auto-save last landed), and the state's wholesale
  // replacement as the restore's landing — the pattern a
  // template fill or a package import arrives by, done in place
  // (see EditorState.replaceProject). Like the Settings page
  // pushed from this header, the screen lands in the shell's
  // light theme.
  Future<void> _openTakes() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProjectTakesScreen(
          library: _projectLibrary,
          projectId: widget.projectId!,
          projectName: widget.projectName ?? 'My Project',
          currentProject: () => _state.project,
          onRestoreProject: _state.replaceProject,
        ),
      ),
    );
  }

  // The logo overlay an export of [project] should carry, or
  // null when it should carry none: the project's logo
  // placement must be ON, the kit must hold a logo, and that
  // logo's file must still be on the phone (a kit pointing at a
  // vanished file exports WITHOUT the logo rather than failing
  // the whole render over a brand mark). The placement comes
  // from the project; the file comes from the kit — the two
  // halves of the logo feature (models/logo_settings.dart).
  LogoOverlay? _logoOverlayFor(Project project) {
    // The placement is off: no logo, whatever the kit holds.
    if (!project.logo.isUsed) return null;
    // The kit's logo file, when one is set.
    final path = _brandKit.logoPath;
    if (path == null) return null;
    // A logo file that has left the phone cannot be overlaid.
    if (!File(path).existsSync()) return null;
    // Both halves present: the overlay the builder needs.
    return LogoOverlay(
      filePath: path,
      position: project.logo.position,
      sizePercent: project.logo.sizePercent,
      opacity: project.logo.opacity,
    );
  }

  // The picture-in-picture overlay an export of [project]
  // should carry, or null when it should carry none: the
  // project's overlay must be ON with a file chosen, that file
  // must still be on the phone (a vanished file exports
  // WITHOUT the overlay rather than failing the whole render
  // over it — the logo's rule), and its window must still meet
  // the timeline (a start at or past the end — the clips were
  // shortened after the overlay was placed — would read a
  // zero-length input, so it is skipped the same way). The
  // placement and timing come from the project; the file check
  // is this screen's, like the logo's two halves.
  MediaOverlay? _mediaOverlayFor(Project project) {
    // The overlay as stored on the project.
    final overlay = project.overlay;
    // Off, or no file chosen: no overlay, whatever else is set.
    if (!overlay.isUsed) return null;
    // A file that has left the phone cannot be overlaid.
    if (!File(overlay.sourcePath!).existsSync()) return null;
    // A window starting at or past the video's end shows
    // nothing: skip it rather than feed ffmpeg an empty input.
    final totalSeconds = project.totalDuration.inMilliseconds / 1000;
    if (overlay.startSeconds >= totalSeconds) return null;
    // Everything present: the overlay the builder needs. The
    // chroma key rides along for a VIDEO only: a photo has no
    // screen to remove (the panel never offers it one), so a
    // stored switch left on from an earlier video pick can
    // never key a photo by accident.
    return MediaOverlay(
      filePath: overlay.sourcePath!,
      isImage: overlay.isImage,
      position: overlay.position,
      // The free place rides along as stored (both halves or
      // neither — the builder's hasFreePlace reads the pair).
      freeX: overlay.freeX,
      freeY: overlay.freeY,
      sizePercent: overlay.sizePercent,
      opacity: overlay.opacity,
      startSeconds: overlay.startSeconds,
      durationSeconds: overlay.durationSeconds,
      chromaEnabled: overlay.chromaEnabled && !overlay.isImage,
      chromaColor: overlay.chromaColor,
      chromaStrength: overlay.chromaStrength,
      // The mix rides along as stored: it applies to photos
      // too (a still can multiply or screen just as a video
      // can — only the key is video-only).
      blend: overlay.blend,
      // The move rides along as stored: the builder spells
      // the track as expressions on the overlay's stream,
      // for a video and a photo alike.
      motion: overlay.motion,
    );
  }

  // How much of the timeline is left from [startSeconds] to the
  // project's end, in seconds — the Overlay panel's Length
  // slider value while the stored length is "to the end" (the
  // slider then shows the span the overlay actually covers).
  double _remainingOverlaySeconds(double startSeconds) {
    // The project's whole length in fractional seconds.
    final total = _state.project.totalDuration.inMilliseconds / 1000;
    // What is left of it from the start (never negative).
    final left = total - startSeconds;
    return left < 0 ? 0 : left;
  }

  // The Overlay panel's "Add overlay video or photo" flow: pick
  // one video or photo and store it as the project's
  // picture-in-picture overlay, switched on. The file is only
  // remembered (path + kind) — the export reads it later. The
  // spot, size and window keep whatever they were, so replacing
  // the file inherits the placement. The pick goes through the
  // screen's picker seam (see HomeScreen.overlayPicker).
  Future<void> _pickOverlay() async {
    // The pick (null when the user cancelled).
    final pick =
        await (widget.overlayPicker?.call() ?? _pickOverlayFromFiles());
    // Cancelled: nothing to do.
    if (pick == null) return;
    // Store the file on the project, switched on (an ordinary
    // undoable edit).
    _state.setOverlay(
      _state.project.overlay.copyWith(
        enabled: true,
        sourcePath: pick.path,
        isImage: pick.isImage,
      ),
    );
  }

  // The platform route behind the Overlay picker seam: the
  // system file picker in media mode (videos and photos
  // together), with the picked file's kind read from its
  // extension.
  Future<OverlayPick?> _pickOverlayFromFiles() async {
    // file_picker with the media type: videos and photos alike.
    final files = await FilePicker.pickFiles(type: FileType.media);
    // The user cancelled the picker: nothing to do.
    if (files.isEmpty) return null;
    // The one chosen file (single pick — one overlay per video).
    final file = files.first;
    // Path of the picked file (null on platforms that stream bytes).
    final path = file.path;
    if (path == null) {
      // No usable file came back: say so plainly instead of
      // storing an overlay the export could never read.
      if (!mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not use ${file.name} as an overlay')),
      );
      return null;
    }
    // The pick, its kind read from the file's extension.
    return (
      path: path,
      name: file.name,
      isImage: _imageExtensions.contains(file.extension?.toLowerCase()),
    );
  }

  // Loads the My Looks shelf from the store into the panel's
  // state. Fire-and-forget from the callers: a failed read leaves
  // the tiles as they were rather than disturbing the editing.
  Future<void> _loadMyLooks() async {
    try {
      // The shelf as stored (newest first).
      final looks = await _looksStore.load();
      // A disposed screen keeps nothing.
      if (!mounted) return;
      setState(() => _myLooks = looks);
    } catch (_) {
      // A shelf that will not read is an empty shelf on screen;
      // the editing itself is never disturbed by it.
    }
  }

  // Loads the My Setups shelf from the store into the panel's
  // state. Fire-and-forget from the callers: a failed read
  // leaves the rows as they were rather than disturbing the
  // editing (the _loadMyLooks habit).
  Future<void> _loadMySetups() async {
    try {
      // The shelf as stored (newest first).
      final setups = await _setupsStore.load();
      // A disposed screen keeps nothing.
      if (!mounted) return;
      setState(() => _mySetups = setups);
    } catch (_) {
      // A shelf that will not read is an empty shelf on screen;
      // the editing itself is never disturbed by it.
    }
  }

  // Loads the My Stickers shelf from the store into the panel's
  // state. Fire-and-forget from the callers: a failed read leaves
  // the thumbnails as they were rather than disturbing the
  // editing (the _loadMyLooks habit).
  Future<void> _loadMyStickers() async {
    try {
      // The shelf as stored (newest first).
      final paths = await _myStickersStore.load();
      // A disposed screen keeps nothing.
      if (!mounted) return;
      setState(() => _myStickers = paths);
    } catch (_) {
      // A shelf that will not read is an empty shelf on screen;
      // the editing itself is never disturbed by it.
    }
  }

  // The Sticker panel's "Add a sticker photo" flow (wave 39):
  // pick one photo, copy it onto the My Stickers shelf (the
  // store copies it into the app's own storage — the project
  // never points at the picker's path), and choose it as the
  // project's sticker in the same step, so the photo the user
  // just added is the one they see chosen. The pick goes
  // through the screen's picker seam (see
  // HomeScreen.stickerImagePicker). A copy that cannot be made
  // names its real reason under the shelf.
  Future<void> _addMySticker() async {
    // The pick (null when the user cancelled).
    final pick = await (widget.stickerImagePicker?.call() ??
        _pickStickerImageFromFiles());
    // Cancelled: nothing to do.
    if (pick == null) return;
    try {
      // Copy the photo onto the shelf (the cap enforced inside).
      final paths = await _myStickersStore.add(pick.path, pick.name);
      if (!mounted) return;
      // The shelf as it now stands, and the new copy chosen as
      // the project's sticker — ONE setSticker, so the choice is
      // one undo step (the copy itself is storage, not an edit).
      setState(() {
        _myStickers = paths;
        _myStickerMessage = '';
      });
      _state.setSticker(
        _state.project.sticker.copyWith(
          emoji: '',
          clearBadge: true,
          imagePath: paths.first,
        ),
      );
    } catch (e) {
      // The copy could not be made: the real reason, plainly,
      // under the shelf — and no sticker was chosen.
      if (!mounted) return;
      setState(() {
        _myStickerMessage = 'That photo could not be added: $e';
      });
    }
  }

  // The platform route behind the sticker-photo picker seam:
  // the system file picker in image mode (photos only — a
  // sticker is a still).
  Future<StickerImagePick?> _pickStickerImageFromFiles() async {
    // file_picker with the image type (the Change photo flow's
    // twin).
    final files = await FilePicker.pickFiles(type: FileType.image);
    // The user cancelled the picker: nothing to do.
    if (files.isEmpty) return null;
    // The one chosen file (single pick — one sticker at a time).
    final file = files.first;
    // Path of the picked file (null on platforms that stream
    // bytes): no usable file, said plainly, like the overlay
    // pick's refusal.
    final path = file.path;
    if (path == null) {
      if (!mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not use ${file.name} as a sticker')),
      );
      return null;
    }
    // The pick: its path and its display name.
    return (path: path, name: file.name);
  }

  // A My Stickers thumbnail's delete (its ✕, or a long-press —
  // the tile offers both): the copy leaves the shelf and is
  // deleted from the app's storage. When the deleted photo was
  // the PROJECT's sticker, the project clears it in the same
  // step — one setSticker, one undo step — so no project is
  // left pointing at a copy that is gone.
  Future<void> _deleteMySticker(String storedPath) async {
    // Remove it from the shelf (the store deletes the copy).
    final paths = await _myStickersStore.remove(storedPath);
    if (!mounted) return;
    setState(() => _myStickers = paths);
    // The project's sticker was this very photo: clear it in
    // the same step (see above).
    final sticker = _state.project.sticker;
    if (sticker.imagePath == storedPath) {
      _state.setSticker(sticker.copyWith(clearImage: true));
    }
  }

  // The Filters panel's "Save this look" flow: a name dialog
  // (prefilled with the next "My Look N", counting the looks
  // already on the shelf), then the current grade is stored as a
  // recipe on the shelf — preset or LUT, intensity, Character
  // and the eleven adjustments, exactly as they stand.
  Future<void> _saveCurrentLook() async {
    // The name the dialog suggests: the next number on the shelf.
    final suggested = 'My Look ${_myLooks.length + 1}';
    // The dialog's answer (null = cancelled). The dialog is its
    // own StatefulWidget so its controller dies with the dialog
    // (the app shell rename dialog's lesson).
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameLookDialog(suggestedName: suggested),
    );
    if (name == null || !mounted) return;
    // A blank name keeps the suggestion — a look is never saved
    // nameless (its tile would have nothing to say).
    final trimmed = name.trim();
    // Save the grade exactly as it stands, and show the new shelf.
    final looks = await _looksStore.addLook(
      trimmed.isEmpty ? suggested : trimmed,
      _state.project.filter,
    );
    if (!mounted) return;
    setState(() {
      _myLooks = looks;
      // A save settles the section: any older outcome line goes.
      _lookMessage = '';
    });
  }

  // The Polish button's flow (wave 50): a confirm sheet FIRST,
  // listing in plain words what one tap will change — and,
  // when the project already holds a grade, naming the look it
  // will replace (the recipe takes the grade slot: a preset or
  // a LUT). Nothing is replaced silently, and the sheet also
  // carries the two promises: the user's clips, words and
  // music are untouched, and Undo takes the whole polish back
  // in one step. Only a confirmed tap lands the recipe
  // (EditorState.applyPolish — one undo step), and the panel's
  // result line then says what was added.
  Future<void> _confirmPolish() async {
    // The grade the project holds now, named for the replace
    // line (null = no grade, so no warning line is printed).
    final replaced =
        PolishRecipe.replacedLookName(_state.project.filter);
    // The sheet's answer (null/false = not now).
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Polish this video?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The change list's heading.
            const Text('Polish will add:'),
            const SizedBox(height: 8),
            // One bulleted plain line per part of the recipe.
            for (final line in PolishRecipe.changeLines)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text('• $line'),
              ),
            // The honest warning, ONLY when a grade stands to
            // be replaced: its name, in the sheet's own words.
            if (replaced != null) ...[
              const SizedBox(height: 8),
              Text(
                'This will replace your current look ($replaced).',
              ),
            ],
            const SizedBox(height: 8),
            // The two promises: nothing of the user's own work
            // moves, and the whole tap undoes as one step.
            const Text(
              'Your clips, words and music stay as they are. '
              'Undo takes the whole polish back in one step.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Polish it'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    // Land the recipe as ONE undo step, then say what landed.
    _state.applyPolish();
    setState(() => _polishMessage = PolishRecipe.resultLine);
  }

  // Applies one saved look to the project — the whole recipe in
  // ONE undo step (EditorState.setFilter). When the look's LUT
  // file is gone from the phone, the rest of the look is applied
  // and the gap is NAMED under the shelf (never a silent
  // substitute grade).
  void _applySavedLook(SavedLook look) {
    // Whether the look's LUT file is gone (checked before the
    // apply, while the look still names it).
    final lutGone = look.lutFileIsGone;
    // The apply itself: the look, or the look without its LUT.
    _state.setFilter(look.settingsToApply);
    setState(() {
      _lookMessage = lutGone
          ? 'This look used a LUT file that is not on this phone '
              'any more — the rest of the look was applied.'
          : '';
    });
  }

  // The Filters panel's "Save current as a setup" flow: when
  // the shelf is FULL the flow says so under the shelf and no
  // dialog opens — a setup is never saved by silently pushing
  // the oldest one out (the setups store's cap rule). Otherwise
  // a name dialog (prefilled with the next "Setup N", counting
  // the setups already on the shelf), then the project's setup
  // is captured exactly as it stands — held slots only, the
  // LUT and photo-sticker rules applied at capture (see
  // SavedSetup.capture).
  Future<void> _saveCurrentSetup() async {
    // The full shelf: say so, save nothing.
    if (_mySetups.length >= SetupsStore.maxSetups) {
      setState(() {
        _setupMessage = 'My Setups is full — up to '
            '${SetupsStore.maxSetups} setups are kept. Delete '
            'one to save another.';
      });
      return;
    }
    // The name the dialog suggests: the next number on the shelf.
    final suggested = 'Setup ${_mySetups.length + 1}';
    // The dialog's answer (null = cancelled). The dialog is its
    // own StatefulWidget so its controller dies with the dialog
    // (the _NameLookDialog lesson).
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _SetupNameDialog(
        title: 'Save this setup',
        initialName: suggested,
        actionLabel: 'Save',
      ),
    );
    if (name == null || !mounted) return;
    // A blank name keeps the suggestion — a setup is never
    // saved nameless (its row would have nothing to say).
    final trimmed = name.trim();
    // Capture the setup exactly as it stands, and show the
    // new shelf.
    final setups = await _setupsStore.addSetup(
      SavedSetup.capture(
        name: trimmed.isEmpty ? suggested : trimmed,
        project: _state.project,
      ),
    );
    if (!mounted) return;
    setState(() {
      _mySetups = setups;
      // A save settles the section: any older outcome line goes.
      _setupMessage = '';
    });
  }

  // Applies one saved setup to the project — every held slot
  // in ONE undo step (EditorState.applySetup). What the setup
  // could not carry (a LUT it only names, a sticker photo) is
  // NAMED under the shelf, never silently dropped (the
  // _applySavedLook habit).
  void _applySavedSetup(SavedSetup setup) {
    // The apply itself: the whole bundle, one undo step.
    _state.applySetup(setup);
    setState(() => _setupMessage = setup.gapNote);
  }

  // A My Setups row's rename flow: a name dialog prefilled
  // with the current name; the renamed setup keeps its place
  // on the shelf and its whole bundle — only the name moves.
  Future<void> _renameSavedSetup(SavedSetup setup) async {
    // The dialog's answer (null = cancelled).
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _SetupNameDialog(
        title: 'Rename setup',
        initialName: setup.name,
        actionLabel: 'Rename',
      ),
    );
    if (name == null || !mounted) return;
    // A blank name keeps the old one — a setup is never
    // renamed into namelessness.
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed == setup.name) return;
    // Rename it and show the shelf as it now stands.
    final setups = await _setupsStore.renameSetup(setup, trimmed);
    if (!mounted) return;
    setState(() => _mySetups = setups);
  }

  // A My Setups row's delete flow: a confirm dialog that says
  // plainly what is and is NOT removed — the saved setup goes;
  // no project changes (a setup already applied stays applied).
  Future<void> _deleteSavedSetup(SavedSetup setup) async {
    // The dialog's answer (null/false = keep).
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this setup?'),
        content: Text(
          '“${setup.name}” will be removed from My Setups. '
          'Your projects are not changed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep'),
          ),
          FilledButton(
            // The destructive choice wears the error colour (the
            // _deleteSavedLook habit).
            style: FilledButton.styleFrom(
              backgroundColor:
                  Theme.of(dialogContext).colorScheme.error,
              foregroundColor:
                  Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    // Remove it and show the shelf as it now stands.
    final setups = await _setupsStore.deleteSetup(setup);
    if (!mounted) return;
    setState(() => _mySetups = setups);
  }

  // The My Looks tile's delete flow: a confirm dialog that says
  // plainly what is and is NOT removed — the saved recipe goes;
  // no project changes (a look already applied stays applied).
  Future<void> _deleteSavedLook(SavedLook look) async {
    // The dialog's answer (null/false = keep).
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this look?'),
        content: Text(
          '“${look.name}” will be removed from My Looks. '
          'Your projects are not changed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep'),
          ),
          FilledButton(
            // The destructive choice wears the error colour (the
            // app shell's project delete habit).
            style: FilledButton.styleFrom(
              backgroundColor:
                  Theme.of(dialogContext).colorScheme.error,
              foregroundColor:
                  Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    // Remove it and show the shelf as it now stands.
    final looks = await _looksStore.deleteLook(look);
    if (!mounted) return;
    setState(() => _myLooks = looks);
  }

  // The My Looks tile's share flow (wave 35): write the look out
  // as a small ".editorlook.json" file in the app's cache folder
  // and hand it to the share sheet, so the user can send their
  // grade to another phone. The shelf keeps the original — the
  // file is a copy. A failure names itself in the section's
  // message line, with the real reason.
  Future<void> _shareSavedLook(SavedLook look) async {
    try {
      // Write the look file (the service owns the folder).
      final file = await _lookShare.writeShareFile(look);
      if (!mounted) return;
      // Hand the file to the share sheet (the package route).
      await _mediaSaver.shareFile(file.path);
    } on LookFileException catch (e) {
      // The file could not be written: its own plain words.
      if (!mounted) return;
      setState(() => _lookMessage = e.message);
    } on MediaSaveException catch (e) {
      // The file was made; only the hand-off failed. Say both
      // halves plainly, with the platform's real reason.
      if (!mounted) return;
      setState(() {
        _lookMessage = 'The look file was made, but the share '
            'sheet could not open: ${e.message}';
      });
    }
  }

  // The real look-file picker: the platform file picker pinned
  // to .json files (a look file's name ends ".editorlook.json").
  // Answers the picked file's path, or null when the user
  // cancels (or the platform hands back no path) — the package
  // importer's picker, mirrored.
  Future<String?> _pickLookFileFromFiles() async {
    // file_picker: pickFiles returns the chosen files directly
    // (an empty list when the user cancels).
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (files.isEmpty) return null;
    return files.first.path;
  }

  // The My Looks shelf's "Bring in a look" flow (wave 35): pick
  // a look file, read it, and — when it IS an Editor look — save
  // it onto this same shelf (the store's cap applies, as for any
  // save). The result line under the shelf says what happened in
  // plain words: the saved line, the LUT line when the sender's
  // look graded through a LUT (the LUT itself never travels in
  // the file — see storage/look_file.dart), or the one refusal
  // line when the file is not an Editor look.
  Future<void> _bringInLook() async {
    // The pick (the injected picker in tests, the real one here).
    final pick = widget.lookFilePicker ?? _pickLookFileFromFiles;
    final path = await pick();
    // Cancelled: nothing to do, nothing to say.
    if (path == null || !mounted) return;
    // Read and parse the file (an unreadable pick parses to
    // null, like a foreign file — one refusal covers both).
    final parsed = await _lookShare.readLookFile(path);
    if (!mounted) return;
    if (parsed == null) {
      setState(() => _lookMessage = notALookFileMessage);
      return;
    }
    // Save it onto the shelf and show the shelf as it stands.
    final looks =
        await _looksStore.addLook(parsed.look.name, parsed.look.filter);
    if (!mounted) return;
    setState(() {
      _myLooks = looks;
      // The result line: the LUT gap named when there is one,
      // the plain saved line otherwise.
      _lookMessage = parsed.usedLut
          ? lookFileLutNote
          : 'Saved the look “${parsed.look.name}”.';
    });
  }

  // Opens a tool's panel, or closes it when the same tool is tapped
  // again — the CapCut habit of one tap on, one tap off.
  void _togglePanel(_ToolPanel panel) {
    // A panel opening re-reads the My Brand kit: the kit may
    // have changed since this editor opened (the user can reach
    // My Brand through the header's Settings and come back), and
    // the brand pieces must show the kit as it stands NOW.
    if (_openPanel != panel) unawaited(_loadBrandKit());
    setState(() {
      _openPanel = _openPanel == panel ? null : panel;
      // Opening Filters: start its sliders from the state's look (they
      // mirror it from then on — see _syncWithState).
      if (_openPanel == _ToolPanel.filters) {
        final look = _state.project.filter;
        // The Fix section's slider starts from the state's fix too.
        _fltDenoise = _state.project.fix.denoise.toDouble();
        _fltBrightness = look.brightness;
        _fltContrast = look.contrast;
        _fltSaturation = look.saturation;
        _fltHighlights = look.highlights;
        _fltShadows = look.shadows;
        _fltSharpen = look.sharpen;
        _fltWarmth = look.warmth;
        _fltTint = look.tint;
        _fltIntensity = look.intensity * 100;
        _fltCharacter = look.character * 100;
        // And refresh the My Looks shelf, so looks saved in the
        // photo editor since this screen opened are here too.
        unawaited(_loadMyLooks());
      }
      // Opening Text: load the field from the state's title (typing
      // writes back on every change from then on).
      if (_openPanel == _ToolPanel.text) {
        _titleController.text = _state.project.title.text;
      }
      // Opening Overlay: start its window sliders from the
      // state's stored window (they mirror it from then on —
      // see _syncWithState).
      if (_openPanel == _ToolPanel.overlay) {
        final overlay = _state.project.overlay;
        _ovlStartSec = overlay.startSeconds;
        _ovlLengthSec = overlay.durationSeconds ??
            _remainingOverlaySeconds(overlay.startSeconds);
        _ovlChromaStrength = overlay.chromaStrength.toDouble();
        // The Free place sliders start from the effective
        // centre too (wave 47): without this they stood at
        // their 88/88 defaults until the next state change —
        // and a first drag would have written that stale
        // axis into the overlay's place.
        final centre = overlay.effectiveCentre;
        _ovlFreeX = centre.x * 100;
        _ovlFreeY = centre.y * 100;
      }
      // Opening Effects: start its Amount slider from the
      // selected clip's stored amount (it mirrors it from then
      // on — see _syncWithState).
      if (_openPanel == _ToolPanel.effects) {
        final amount = _state.selectedClip?.effectAmount;
        if (amount != null) _fxAmount = amount.toDouble();
      }
      // Opening Trim: start its Split point slider from the
      // state's split point for the selected clip (the middle
      // until the user sets one — it mirrors it from then on,
      // see _syncWithState).
      if (_openPanel == _ToolPanel.trim) {
        final selected = _state.selectedClip;
        if (selected != null) {
          _splitPointSec =
              _state.splitOffsetFor(selected).inMilliseconds / 1000;
        }
      }
      // Opening Audio: start its volume slider from the state's
      // stored music volume (it mirrors it from then on — see
      // _syncWithState).
      if (_openPanel == _ToolPanel.audio) {
        _audioVolume = _state.project.audio.musicVolume;
        // The envelope composer starts at the beginning of the
        // video, at the music's own volume — the natural first
        // point to place.
        _envTime = 0;
        _envLevel = _state.project.audio.musicVolume;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // The theme accent, read fresh on every build.
    final accent = Theme.of(context).colorScheme.primary;

    return Scaffold(
      appBar: AppBar(
        // Back, when the shell pushed this editor: returns to the
        // shell. The project is already saved (every edit writes
        // through), so leaving needs no confirmation — the CapCut
        // drafts habit (teardown C3/C5).
        leading: widget.onClose == null
            ? null
            : IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Back',
                onPressed: _exporting || _importing ? null : widget.onClose,
              ),
        // The wordmark: nothing competes with it for the bar's
        // width (Wave R1).
        title: const Text('Cutroom'),
        actions: [
          // Ask (wave 77): the quick-commands panel — type
          // the job in plain words and Ask opens the real
          // tool for it. An icon button, so the bar keeps
          // its shape on narrow phones (the Export pill
          // beside it keeps the bar's one loud action).
          IconButton(
            // A key so tests can address the very button.
            key: const ValueKey<String>('header-ask'),
            icon: const Icon(Icons.question_answer_outlined),
            tooltip: 'Ask',
            onPressed: _exporting || _importing
                ? null
                : () => unawaited(_openAsk()),
          ),
          // Export, always visible at the top-right (checklist
          // item 70 — CapCut keeps it there too): the same action
          // as the tool line's Export tool, opening the Export
          // panel and starting the render. Disabled while busy or
          // when there is nothing to export, exactly like the
          // tool. Since wave 28 it wears the design's cyan
          // gradient pill (GradientPillButton — a real
          // FilledButton under the gradient, same key and size).
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: GradientPillButton(
              label: 'Export',
              // The key stays on the button itself, so tests
              // address the very control a user presses (the
              // tool line has its own Export tool).
              buttonKey: const ValueKey<String>('header-export'),
              onPressed: _exporting || _importing || _state.project.isEmpty
                  ? null
                  : _export,
            ),
          ),
          // Takes (wave 48): this project's saved versions,
          // one tap away in the header — the editor is where the
          // live project stands, so it is where a take is saved
          // and gone back to. Only when the shell handed in the
          // project's library id: a standalone editor has no
          // library slot to keep takes for.
          if (widget.projectId != null)
            IconButton(
              // A key so tests can address the very button.
              key: const ValueKey<String>('header-takes'),
              icon: const Icon(Icons.bookmark),
              tooltip: 'Takes',
              onPressed: _exporting || _importing
                  ? null
                  : () => unawaited(_openTakes()),
            ),
          // The Settings gear. Account, new-project defaults, the
          // version line and Updates all live on the Settings
          // screen it opens — they used to be squeezed into this
          // bar next to Undo, which clipped off the edge of narrow
          // phones (sal's v2.0.x screenshots).
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: 'Settings',
            onPressed: _exporting || _importing
                ? null
                : () async {
                    // Settings is a page over the editor; when
                    // the user comes back, the tool line re-reads
                    // its arrangement (wave 41), so a change made
                    // in Settings is in the line at once.
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => SettingsScreen(
                          accountStore: _accountStore,
                          defaultsStore: _defaultsStore,
                          projectLibrary: _projectLibrary,
                          autoSaveSwitch: widget.autoSaveSwitch,
                          onAccentChanged: widget.onAccentChanged,
                          // The My Brand kit, so Settings' About
                          // section carries its My Brand row here
                          // too (the shell passes its own store
                          // over the same strings — one kit).
                          brandStore: _brandStore,
                          // The tool-line store, so Settings'
                          // Editing defaults carries its Tool
                          // line row here too (the shell passes
                          // its own store over the same strings).
                          toolLineStore: _toolLineStore,
                        ),
                      ),
                    );
                    // Back from Settings: re-read the tool-line
                    // arrangement for the bottom line.
                    await _loadToolLine();
                  },
          ),
        ],
      ),
      // The fixed editor column: no page scrolling, ever. Preview
      // flexes, everything else keeps its own fixed height.
      body: Column(
        children: [
          // 1. Preview (flexible — takes whatever height is left).
          Expanded(child: _buildPreview(accent)),
          // 2. Timeline strip (fixed height, scrolls sideways only).
          _buildTimeline(accent),
          // 3. Status line: total length or the empty-project hint.
          _buildStatusLine(),
          // 3a. The first-video step line (wave 46), while the
          // guided run is live: one gentle line under the
          // status line naming the next step. It steps aside
          // while a tool panel is open — the panels' heights
          // are budgeted to the pixel, so the line takes room
          // only from the flexible preview — and returns when
          // the panel closes, until a second project exists or
          // a first export ends the run for good.
          if (_guideLine != null && _panelToShow() == null)
            _buildGuideLine(_guideLine!),
          // 3b. The missing-files notice (wave 44), while it
          // stands: the files this project uses that were not
          // found when the editor opened, named up front. It
          // steps aside while a tool panel is open — the
          // panels' heights are budgeted to the pixel, so the
          // notice takes room only from the flexible preview —
          // and returns when the panel closes, until the user
          // dismisses it.
          if (_missingFilesNotice.isNotEmpty && _panelToShow() == null)
            _buildMissingFilesNotice(),
          // 4. The open tool's panel (or the export panel while an
          // export is running / has a result to show).
          if (_panelToShow() != null) _buildPanel(_panelToShow()!),
          // 5. The tool line, fixed at the bottom.
          _buildToolLine(),
        ],
      ),
    );
  }

  // Which panel should be visible right now: the user's open tool, or
  // the Export panel whenever an export is running or has spoken.
  _ToolPanel? _panelToShow() {
    // An export in flight (or with a message) always wins the panel
    // area — its progress and result must stay in front of the user.
    if (_exporting || _exportMessage.isNotEmpty) return _ToolPanel.export;
    // Otherwise whatever tool the user opened (possibly none).
    return _openPanel;
  }

  // The preview area: a box letterboxed to the project's canvas
  // shape, holding the selected clip's player plus its transport
  // controls (big play/pause, elapsed/total, seek slider) — or, when
  // there is no clip to play, the empty state (see _buildEmptyState).
  Widget _buildPreview(Color accent) {
    // The selected clip, if any.
    final clip = _state.selectedClip;
    // The player built for that clip, if any.
    final player = _player;
    // True when the player is loaded and can show frames.
    final ready = player != null &&
        player.value.isInitialized &&
        _playerClipId == clip?.id;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      child: Center(
        child: AspectRatio(
          // The box follows the chosen canvas shape.
          aspectRatio: _canvasAspect(),
          child: Container(
            decoration: BoxDecoration(
              // With a clip the box stays pure black, so the video
              // letterboxes honestly. With no clip it uses the
              // design system's raised dark gradient instead of a
              // dead hole.
              color: clip == null ? null : AppColors.preview,
              gradient: clip == null
                  ? const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [AppColors.surfaceRaised, AppColors.background],
                    )
                  : null,
              border: Border.all(color: AppColors.divider),
              borderRadius: BorderRadius.circular(AppSpacing.tileRadius),
            ),
            child: clip == null
                // No clip yet: the empty state (big "+" + labels).
                ? _buildEmptyState(accent)
                : !ready
                    // A clip is selected but its video is still loading.
                    ? const Center(
                        child: CircularProgressIndicator(color: Colors.white),
                      )
                    // The video itself, with transport controls overlaid.
                    : _buildPlayerStack(player),
          ),
        ),
      ),
    );
  }

  // The empty state (Wave R1): what the preview box shows before the
  // first video is added — a big accent-coloured circular "+" button
  // that runs the SAME import flow as the Add Video tool, its label
  // under it, and one small line saying what to do. It replaces the
  // old plain-text placeholder inside a giant black box, which read
  // as dead space on a first open.
  Widget _buildEmptyState(Color accent) {
    // Busy states disable the button, exactly like the tool line's
    // Add Video tool (an import or export is already running).
    final busy = _importing || _exporting;
    return Center(
      // The whole empty state scales down a touch when the
      // preview box is squeezed — a tall panel (Filters, Text,
      // Audio) open on an empty project leaves the box only a
      // few dozen pixels tall and barely wider, where the
      // labels would wrap into a tall stack and overflow the
      // box (found by wave 50's empty-project test). The
      // status line's FittedBox habit, applied to the whole
      // state: at normal sizes nothing changes at all.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The big round "+": a filled accent circle with a
            // dark plus, rippling on tap. A key addresses it in
            // tests.
            Material(
              color: accent,
              shape: const CircleBorder(),
              child: InkWell(
                key: const ValueKey<String>('empty-add-video'),
                customBorder: const CircleBorder(),
                onTap: busy ? null : _addVideos,
                child: const SizedBox(
                  width: 76,
                  height: 76,
                  child: Icon(Icons.add, size: 40, color: Colors.black87),
                ),
              ),
            ),
            const SizedBox(height: 12),
            // The button's name, in words under it.
            const Text(
              'Add Video',
              style: TextStyle(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            // One small line: what this screen is waiting for.
            const Text(
              'Tap to add your first video',
              style: TextStyle(color: Colors.white54, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }

  // The playing preview: the video frame (letterboxed inside the canvas
  // box), a big centre play/pause button, and a bottom transport bar
  // with elapsed time, a seek slider and total time. The bar speaks
  // EXPORT time: its total is the clip's used duration (trim length /
  // speed, the one helper on Clip) and its elapsed is the player's
  // source position converted by the same speed, so the numbers match
  // the timeline card and the exported video.
  Widget _buildPlayerStack(VideoPlayerController player) {
    // The selected clip (the stack only exists when there is one).
    final clip = _state.selectedClip;
    // The clip's speed (1.0 when somehow unknown): positions convert
    // between source time and export time through it.
    final speed = clip?.speed ?? 1.0;
    // The used length of the clip in export time — the preview's
    // "total". The MOVING part only (Clip.playedDuration): the
    // preview plays the source file's window, and a freeze's
    // held frames are an export-time construction that does not
    // exist in the file to play or to seek into — the bar and
    // the seek conversion below live inside the window. (The
    // timeline card and the status line, which speak of the
    // finished video, show the full length, hold included.)
    // Falls back to the raw window if there is no clip.
    final total =
        clip?.playedDuration ?? (_playerTrimEnd - _playerTrimStart);
    // Where playback sits, converted from source time to export time
    // (at 2x, four source seconds are two export seconds). Duration has
    // no clamp(), so the value is pinned by hand: never negative, never
    // past the end shown by the total label.
    var elapsed = Duration(
      microseconds:
          ((player.value.position - _playerTrimStart).inMicroseconds /
                  speed)
              .round(),
    );
    if (elapsed < Duration.zero) elapsed = Duration.zero;
    if (elapsed > total) elapsed = total;
    // Total in fractional seconds, the slider's maximum.
    final totalSec = total.inMilliseconds / 1000;

    return Stack(
      alignment: Alignment.center,
      children: [
        // The video frame, kept at its own shape inside the box.
        AspectRatio(
          aspectRatio: player.value.aspectRatio,
          child: VideoPlayer(player),
        ),
        // One big play/pause button in the middle.
        IconButton(
          iconSize: 64,
          color: Colors.white,
          icon: Icon(
            player.value.isPlaying
                ? Icons.pause_circle_filled
                : Icons.play_circle_fill,
          ),
          onPressed: () {
            setState(() {
              // Toggle between playing and paused.
              if (player.value.isPlaying) {
                player.pause();
              } else {
                player.play();
              }
            });
          },
        ),
        // Transport bar along the bottom of the preview box.
        Positioned(
          left: 8,
          right: 8,
          bottom: 4,
          child: Row(
            children: [
              // Elapsed time inside the trim window.
              Text(
                formatDuration(elapsed),
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
              // The seek slider fills the space between the two times.
              Expanded(
                child: Slider(
                  value: (elapsed.inMilliseconds / 1000).clamp(0, totalSec),
                  min: 0,
                  max: totalSec > 0 ? totalSec : 1,
                  onChanged: (v) {
                    // The slider speaks export time; the player needs
                    // source time: trim start + offset × speed.
                    player.seekTo(
                      _playerTrimStart +
                          Duration(
                            microseconds: (v * speed *
                                    Duration.microsecondsPerSecond)
                                .round(),
                          ),
                    );
                  },
                ),
              ),
              // Total used length of the clip.
              Text(
                formatDuration(total),
                style: const TextStyle(color: Colors.white, fontSize: 12),
              ),
            ],
          ),
        ),
        // The caption standing at this moment of the preview
        // (wave 68): the line the export will draw here,
        // stood over the playing clip so captions can be
        // checked where they will land — in the Clipper look
        // with the spoken word lit, exactly as the render
        // draws it. Nothing stands when no line covers the
        // moment (see _buildPreviewCaption).
        _buildPreviewCaption(clip, elapsed),
      ],
    );
  }

  // The preview's caption (wave 68): the caption line
  // standing at the preview's current moment, drawn as live
  // text over the player — the standard look in its bar and
  // colour, the Clipper look in Montserrat capitals with the
  // word being spoken lit in the accent yellow (the same
  // windows the export renders by — captionHighlightWindows,
  // read through captionLineAt / captionActiveWordIndex, so
  // the preview and the render can never disagree about
  // which word is lit). An empty box when the clip is
  // ignored, captions are off, or no line covers the moment:
  // the stack then looks exactly as it always has.
  Widget _buildPreviewCaption(Clip? clip, Duration elapsed) {
    // No clip, or an ignored one (it has no timeline
    // position to stand a caption on): nothing stands.
    if (clip == null || clip.ignored) return const SizedBox.shrink();
    // The project's captions, and the switch.
    final captions = _state.project.captions;
    if (!captions.enabled) return const SizedBox.shrink();
    // Where this clip's window starts on the timeline.
    final timelineStart = clipTimelineStart(_state.project, clip);
    if (timelineStart == null) return const SizedBox.shrink();
    // The preview's moment on the timeline, in seconds:
    // the clip's start plus the played position inside its
    // window (the stack's own elapsed, export time).
    final moment = (timelineStart + elapsed).inMicroseconds / 1e6;
    // The line standing at that moment, if any.
    final line = captionLineAt(captions, moment);
    if (line == null) return const SizedBox.shrink();
    // The caption's place: across the frame, centred, just
    // above the transport bar.
    return Positioned(
      left: 24,
      right: 24,
      bottom: 52,
      child: Center(
        child: captions.style.look == CaptionLook.clipper
            ? _previewClipperCaption(line, moment)
            : _previewStandardCaption(line, captions.style),
      ),
    );
  }

  // The preview caption in the STANDARD look: the line's
  // words in the style's colour, on its bar when the style
  // asks for one — the export's drawing, in live text.
  Widget _previewStandardCaption(CaptionLine line, CaptionStyle style) {
    return Container(
      // The bar's padding (nothing when the letters stand
      // plain — the container then wraps the text exactly).
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: style.background == CaptionBackground.bar
          ? BoxDecoration(
              color: const Color(0xA6000000),
              borderRadius: BorderRadius.circular(6),
            )
          : null,
      child: Text(
        line.text,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Color(style.color.argb),
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  // The preview caption in the CLIPPER look (wave 68):
  // Montserrat Black capitals, white with a black outline —
  // a stroked copy of the line under the filled one, the
  // renderer's own technique — with the word being spoken
  // at [moment] filled in the accent yellow.
  Widget _previewClipperCaption(CaptionLine line, double moment) {
    // The words as drawn: uppercased, split in order (the
    // renderer's rule — the indices here are the indices
    // captionActiveWordIndex speaks of).
    final words = line.text
        .toUpperCase()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .toList();
    // The word lit at this moment (-1: none — a line
    // without timings stands all white).
    final active = captionActiveWordIndex(line, moment);
    // The letters' shared face.
    const face = TextStyle(
      fontFamily: 'Montserrat',
      fontWeight: FontWeight.w900,
      fontSize: 17,
    );
    // Builds the line as rich text, each word styled by
    // [styleFor] — the outline copy and the fill copy share
    // this layout, so they can never drift apart.
    RichText buildLine(TextStyle Function(int) styleFor) {
      return RichText(
        textAlign: TextAlign.center,
        text: TextSpan(
          children: [
            for (var i = 0; i < words.length; i++)
              TextSpan(
                text: i == words.length - 1 ? words[i] : '${words[i]} ',
                style: styleFor(i),
              ),
          ],
        ),
      );
    }

    return Stack(
      alignment: Alignment.center,
      children: [
        // The outline: the whole line stroked in black.
        buildLine(
          (_) => face.copyWith(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3.5
              ..strokeJoin = StrokeJoin.round
              ..color = const Color(0xFF000000),
          ),
        ),
        // The fill: white words, the spoken one yellow.
        buildLine(
          (i) => face.copyWith(
            color: Color(
              i == active ? clipperAccentArgb : 0xFFFFFFFF,
            ),
          ),
        ),
      ],
    );
  }

  // The aspect ratio of the preview box for the project's canvas: the
  // fixed presets use their own shape; "original" follows the first
  // clip's own shape when it is known, else the 16:9 fallback.
  double _canvasAspect() {
    // The chosen canvas preset.
    final canvas = _state.project.canvas;
    switch (canvas) {
      case CanvasPreset.portrait916:
        // 9:16 — tall reels shape.
        return 9 / 16;
      case CanvasPreset.landscape169:
        // 16:9 — classic video shape.
        return 16 / 9;
      case CanvasPreset.square11:
        // 1:1 — square shape.
        return 1.0;
      case CanvasPreset.original:
        // The first clip decides the shape when its size is known.
        final clips = _state.project.clips;
        if (clips.isNotEmpty &&
            clips.first.sourceWidth > 0 &&
            clips.first.sourceHeight > 0) {
          return clips.first.sourceWidth / clips.first.sourceHeight;
        }
        // Nothing known yet: fall back to the classic shape.
        return 16 / 9;
    }
  }

  // The horizontal timeline strip: one card per clip, in order. Tapping
  // a card selects that clip for the preview and the tools. Fixed
  // height; the strip itself scrolls sideways only. Each card is a
  // _TimelineCard: a filmstrip once its frames are extracted, the
  // plain name + length card until then.
  //
  // Wave 24 adds drag-to-reorder ON TOP of that same strip: a
  // long-press picks a card up and the user slides it along the
  // strip to its new place. Route choice, for whoever maintains
  // this next: the strip stays the plain ListView.separated it has
  // always been, and each card is wrapped in a DragTarget +
  // LongPressDraggable pair — ReorderableListView was rejected
  // because it replaces the list widget itself (losing the
  // separator structure and the strip's exact metrics), imposes
  // its own (oldIndex, adjusted newIndex) reporting that would
  // need translating back into EditorState.moveClip's final-index
  // meaning, and gives no say over the drag ghost. The wrapper
  // route preserves the filmstrip cards, the horizontal scroll
  // (a plain sideways drag still scrolls; only a held press picks
  // a card up) and tap-to-select (a quick tap never starts a
  // drag) exactly as they were.
  Widget _buildTimeline(Color accent) {
    // The clips in timeline order.
    final clips = _state.project.clips;
    // No clips: the strip takes no space at all.
    if (clips.isEmpty) {
      return const SizedBox.shrink();
    }
    // The strip with the marker ticks laid over its top edge
    // (wave 34): the Stack takes the strip's own height, and
    // the ticks float above the cards without moving any of
    // them — presentation only, the cards below are untouched.
    return Stack(
      children: [
        _buildTimelineStrip(accent, clips),
        _buildMarkerTicks(accent),
      ],
    );
  }

  // The marker ticks over the timeline strip (wave 34): one
  // small accent tick per marker, laid across the strip's top
  // edge at the marker's proportional position — its seconds
  // over the project's total length, across the strip's whole
  // width. The layer is pointer-transparent (taps and drags
  // pass through to the cards), reserves no height of its own,
  // and paints nothing at all when there are no markers.
  Widget _buildMarkerTicks(Color accent) {
    // The project's markers and its total length, in seconds.
    final markers = _state.project.markers;
    final totalSeconds = _state.project.totalDuration.inMilliseconds / 1000;
    if (markers.isEmpty || totalSeconds <= 0) {
      return const SizedBox.shrink();
    }
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: 10,
      child: IgnorePointer(
        child: LayoutBuilder(
          builder: (context, constraints) {
            // The strip's full width: a marker's fraction of
            // the total length becomes the same fraction of it.
            final width = constraints.maxWidth;
            return Stack(
              // A key so tests can find the tick layer.
              key: const ValueKey<String>('marker-ticks'),
              children: [
                for (var i = 0; i < markers.length; i++)
                  Positioned(
                    // The tick centred on its position, pinned
                    // inside the strip at the two ends.
                    left: _tickLeft(markers[i], totalSeconds, width),
                    top: 0,
                    child: Container(
                      // A key so tests can address each tick.
                      key: ValueKey<String>('marker-tick-$i'),
                      width: 2,
                      height: 8,
                      color: accent,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  // Where one marker's tick sits: its fraction of the total
  // length across the strip's width, centred on the point and
  // pinned so the tick never hangs off either end.
  double _tickLeft(double markerSeconds, double totalSeconds, double width) {
    // The tick's left edge: the position minus half its width.
    var left = markerSeconds / totalSeconds * width - 1;
    if (left < 0) left = 0;
    if (left > width - 2) left = width - 2;
    return left;
  }

  // The timeline strip itself: the scrolling row of clip cards
  // (its own head comment above _buildTimeline tells the full
  // story, drag wrappers and all).
  Widget _buildTimelineStrip(Color accent, List<Clip> clips) {
    return SizedBox(
      height: 84,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: clips.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          // The clip this card stands for.
          final clip = clips[index];
          // The card itself, exactly as it has always been built.
          final card = _TimelineCard(
            clip: clip,
            index: index,
            isSelected: clip.id == _state.selectedClipId,
            accent: accent,
            thumbnails: _thumbnails,
            onTap: () => _state.selectClip(clip.id),
          );
          // The slot this card sits in: a drop target for a card
          // being dragged, a sideways shift while another card is
          // dragged across it, and the long-press handle that
          // picks this card up — in that order, outside in. The
          // target works in SLOT indexes (layout positions), never
          // pixels, so the transforms below can move cards
          // visually without moving their targets.
          return DragTarget<int>(
            // Every slot accepts, including the dragged card's
            // own: dropping back where the card started is a real
            // drop that EditorState.moveClip answers with its
            // same-index no-op — no reorder, no undo step.
            onWillAcceptWithDetails: (details) =>
                details.data >= 0 && details.data < clips.length,
            // The pointer is over this slot: it becomes the slot
            // the dragged clip would land in, and the cards
            // between here and the start shift to show the gap.
            onMove: (details) => _noteDragHover(index),
            // The drop: ONE commit through the same moveClip the
            // Move Left / Move Right tools call, so a drag and
            // the buttons can never disagree about what a move
            // means (one undo step; selection, stored by clip id,
            // follows the clip on its own).
            //
            // Template plans need no special case here, for the
            // same reason the buttons never did: a plan's
            // fullness is DERIVED from the clip count alone, which
            // a reorder never changes, and slot-fitting happens
            // only when a clip is ADDED (EditorState._fitToSlot,
            // keyed by the landing position) — so after any
            // reorder the next added clip still fills the next
            // slot and is fitted to it, and every clip keeps the
            // trim it was fitted with when it landed.
            onAcceptWithDetails: (details) =>
                _state.moveClip(details.data, index),
            builder: (context, candidateData, rejectedData) {
              return Transform.translate(
                // The live shift: while a drag runs, the cards
                // between the dragged card and the hovered slot
                // slide one stride toward the dragged card's home,
                // so the empty place is seen at the hovered slot —
                // exactly where the drop will put the clip. The
                // shift is INSTANT (no animation) on purpose: on
                // drop the layout itself changes in the same
                // frame, and an animated transform would then
                // slide the already-home cards in from off-strip.
                offset: Offset(_dragShiftFor(index), 0),
                child: LongPressDraggable<int>(
                  // The slot this card would leave from.
                  data: index,
                  // Deliberately NO axis lock: the ghost follows
                  // the finger freely, so lifting the card off the
                  // strip and letting go out there cancels the
                  // drag (no slot accepts, nothing is committed) —
                  // an axis-locked ghost would stay glued to the
                  // strip's line and drop on whatever slot shares
                  // the pointer's x, however far up it was let go.
                  // The drag begins: remember where the card
                  // started and that it is hovering its own slot
                  // until the pointer says otherwise.
                  onDragStarted: () {
                    setState(() {
                      _dragFromIndex = index;
                      _dragHoverIndex = index;
                    });
                  },
                  // The drag is over — dropped on a slot (the
                  // commit already happened in onAcceptWithDetails)
                  // or cancelled outside every slot (nothing was
                  // committed): either way the strip forgets the
                  // drag, and every shift falls back to zero.
                  onDragEnd: (details) => _endClipDrag(),
                  // The lifted card: the same card again, a touch
                  // larger and shadowed, over the page background
                  // so a selected card's translucent accent fill
                  // reads exactly as it does on the strip.
                  feedback: _buildDragFeedback(
                    clip: clip,
                    index: index,
                    isSelected: clip.id == _state.selectedClipId,
                    accent: accent,
                  ),
                  // While this card is lifted, its home slot shows
                  // the gap the other cards shift around.
                  childWhenDragging: _buildDragGap(),
                  child: card,
                ),
              );
            },
          );
        },
      ),
    );
  }

  // How far sideways the card at [index] slides while a reorder
  // drag is running: one stride (the 120-wide card + the 8-wide
  // separator) toward the dragged card's home slot when this card
  // sits between that home and the hovered slot, zero otherwise —
  // and always zero for the dragged card itself (its own slot is
  // the gap placeholder's place, not a shifting card).
  double _dragShiftFor(int index) {
    // The drag in flight, if any.
    final from = _dragFromIndex;
    final hover = _dragHoverIndex;
    if (from == null || hover == null || index == from) return 0;
    // One card + one separator: the distance between neighbouring
    // slots' left edges.
    const stride = 128.0;
    // Dragging right: the cards the pointer has passed slide left.
    if (from < hover && index > from && index <= hover) return -stride;
    // Dragging left: the cards the pointer has passed slide right.
    if (hover < from && index >= hover && index < from) return stride;
    return 0;
  }

  // Notes that a reorder drag is hovering [index] — the slot the
  // dragged clip would land in if dropped now. Called on every
  // pointer move over a slot, so it only rebuilds when the hovered
  // slot actually changes. There is deliberately no matching
  // "clear on leave": leaving one slot for the next fires the
  // next slot's move right after, and leaving the strip entirely
  // keeps the last hovered slot as the shown target until the
  // drag ends (a drop out there cancels anyway).
  void _noteDragHover(int index) {
    if (_dragFromIndex == null || _dragHoverIndex == index) return;
    setState(() => _dragHoverIndex = index);
  }

  // Forgets the reorder drag in flight (its drop already committed
  // in the target, or it was cancelled and committed nothing):
  // every card's shift falls back to zero with the next build.
  void _endClipDrag() {
    if (_dragFromIndex == null) return;
    setState(() {
      _dragFromIndex = null;
      _dragHoverIndex = null;
    });
  }

  // The lifted copy of a card while it is being dragged: the same
  // _TimelineCard, scaled a touch and given a soft shadow, over an
  // opaque patch of the page background (a selected card's fill is
  // translucent accent — over a bare transparent ghost it would
  // wash out against whatever scrolls beneath the pointer). Its
  // tap does nothing: the ghost is a picture, not a control.
  Widget _buildDragFeedback({
    required Clip clip,
    required int index,
    required bool isSelected,
    required Color accent,
  }) {
    return Material(
      // The ghost needs a Material ancestor for the card's InkWell;
      // transparent, so only the card itself paints.
      type: MaterialType.transparency,
      child: Transform.scale(
        // The lift: five percent larger, no more — the card must
        // still read as the same card in the same strip.
        scale: 1.05,
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: BorderRadius.circular(10),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 12,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: _TimelineCard(
            clip: clip,
            index: index,
            isSelected: isSelected,
            accent: accent,
            thumbnails: _thumbnails,
            onTap: () {},
          ),
        ),
      ),
    );
  }

  // The empty place a lifted card leaves at home: the card's own
  // footprint as a faint raised outline, so the strip's rhythm
  // (and the gap the other cards shift around) stays visible
  // while the card is away.
  Widget _buildDragGap() {
    return Container(
      // The card's fixed footprint (see _TimelineCard).
      width: 120,
      height: 84,
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised.withValues(alpha: 0.35),
        border: Border.all(color: AppColors.divider),
        borderRadius: BorderRadius.circular(10),
      ),
    );
  }

  // The one-line status under the timeline: the project's total
  // length, or the empty-project hint in the same place — and, at the
  // row's right end, the Undo and Redo buttons (Wave R1 moved Undo
  // here from the crowded header; the shell wave added Redo beside
  // it: always visible, each greyed out when its stack is empty).
  //
  // A project being filled from a structural template shows the
  // plan instead while slots remain ("Clip 2 of 6 — about 1.5
  // seconds"): the next place to fill is the one thing the user
  // needs to know. Once every slot is filled the line goes back
  // to the total length, like any other project.
  Widget _buildStatusLine() {
    // The project being edited.
    final project = _state.project;
    // The template plan's line for this many clips, when the
    // project carries a plan with places still to fill.
    final planLine =
        project.templatePlan?.statusLineFor(project.clips.length);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: Row(
        children: [
          // The status words take the row's left side. They must
          // stay on ONE line: this row is fixed chrome in a column
          // whose heights are budgeted to the pixel (the panels'
          // screen-minus-312 cap), and a wrapped second or third
          // line grows the row and pushes the capped panel off the
          // bottom of a small phone — which is exactly what
          // happened when Redo joined Undo and narrowed the words'
          // share of a 320-wide screen. So the words scale down a
          // touch when space is tight instead of wrapping
          // (FittedBox with scaleDown: at normal widths nothing
          // changes at all).
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                planLine ??
                    (project.isEmpty
                        ? 'No clips yet — add a video to start.'
                        : 'Total length: '
                            '${formatDuration(project.totalDuration)}'),
                softWrap: false,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: AppColors.muted,
                ),
              ),
            ),
          ),
          // Undo: restores the project from before the last edit.
          // Compact density keeps this row slim.
          IconButton(
            icon: const Icon(Icons.undo),
            tooltip: 'Undo',
            visualDensity: VisualDensity.compact,
            onPressed: _state.canUndo ? _state.undo : null,
          ),
          // Redo: re-applies the edit Undo just took back. Greyed
          // until an undo leaves something on the redo stack, and
          // cleared again by any fresh edit (EditorState's rule).
          IconButton(
            icon: const Icon(Icons.redo),
            tooltip: 'Redo',
            visualDensity: VisualDensity.compact,
            onPressed: _state.canRedo ? _state.redo : null,
          ),
        ],
      ),
    );
  }

  // The missing-files notice (wave 44): a warning box directly
  // under the status line, in the export result box's shape but
  // amber — this is a heads-up, not a failure. It names the
  // files the open-time check could not find and carries one
  // way out: "Got it" dismisses it for the rest of this open
  // (the check does not run again, and nothing about the
  // project changes either way). While a tool panel is open
  // the notice is not built at all (see the body column): the
  // panels' heights are budgeted to the pixel, and the notice
  // may only ever take room from the flexible preview.
  Widget _buildMissingFilesNotice() {
    return Padding(
      // The page margin, like the panels below it.
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: Container(
        // A key so tests can address the notice directly.
        key: const ValueKey<String>('missing-files-notice'),
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        decoration: BoxDecoration(
          color: Colors.orange.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            // The sentence itself: the gaps, named.
            Expanded(child: Text(_missingFilesNotice)),
            // The one way out: dismiss for this open.
            TextButton(
              // A key so tests can tap the very button.
              key: const ValueKey<String>('missing-files-got-it'),
              onPressed: () =>
                  setState(() => _missingFilesNotice = ''),
              child: const Text('Got it'),
            ),
          ],
        ),
      ),
    );
  }

  // The first-video step line for right now (wave 46), or
  // null when no guidance stands: the guided run is done (a
  // first export happened — see _markGuidedDone), or the
  // open project is not the user's only one. While the ONLY
  // project is still empty the line is step 1; once it holds
  // a clip, steps 2 and 3 — the Home card's steps, in the
  // card's own words (see app_shell.dart's _FirstVideoCard).
  String? get _guideLine {
    // The run is over — or was never this project's to give.
    if (_guidedDone || !_guideOnlyProject) return null;
    // No clips yet: step 1, naming the very button.
    if (_state.project.isEmpty) {
      return 'Step 1 — add your clips with the Add Video button below.';
    }
    // Clips in: steps 2 and 3 in one gentle line.
    return 'Step 2 — try Filters or Text below. '
        'Step 3 — Export at the top when you are ready.';
  }

  // The first-video step line (wave 46): one gentle line
  // directly under the status line while the guided first
  // run is live (see _guideLine) — a soft accent panel, not
  // a warning: nothing is wrong, the app is just showing the
  // next step. Like the missing-files notice it steps aside
  // while a tool panel is open (see the body column): the
  // panels' heights are budgeted to the pixel, and the line
  // may only ever take room from the flexible preview.
  Widget _buildGuideLine(String line) {
    return Padding(
      // The page margin, like the panels below it.
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: Container(
        // A key so tests can address the line directly.
        key: const ValueKey<String>('first-video-guide-line'),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          // The accent at a whisper: guidance, not an alarm.
          color: Theme.of(context)
              .colorScheme
              .primary
              .withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            // A small flag glyph: a marker, not a warning.
            Icon(
              Icons.flag_outlined,
              size: 16,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 8),
            // The step words themselves.
            Expanded(child: Text(line)),
          ],
        ),
      ),
    );
  }

  // The panel area above the tool line: shows the open tool's controls
  // (Trim / Size / Filters / Speed / Transition / Text / Audio /
  // Quality) or the Export progress and result. A close button hides
  // tool panels; the Export panel hides itself once a new tool opens.
  Widget _buildPanel(_ToolPanel panel) {
    return Padding(
      // The shared panel surface sits inside the page margin.
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: PanelCard(
        padding: const EdgeInsets.all(12),
        child: switch (panel) {
        _ToolPanel.trim => _buildTrimPanel(),
        _ToolPanel.size => _buildSizePanel(),
        _ToolPanel.filters => _buildFiltersPanel(),
        _ToolPanel.effects => _buildEffectsPanel(),
        _ToolPanel.speed => _buildSpeedPanel(),
        _ToolPanel.transition => _buildTransitionPanel(),
        _ToolPanel.text => _buildTextPanel(),
        _ToolPanel.captions => _buildCaptionsPanel(),
        _ToolPanel.sticker => _buildStickerPanel(),
        _ToolPanel.overlay => _buildOverlayPanel(),
        _ToolPanel.audio => _buildAudioPanel(),
        _ToolPanel.quality => _buildQualityPanel(),
          _ToolPanel.export => _buildExportPanel(),
        },
      ),
    );
  }

  // A panel header row: the tool's name on the left and a close button
  // on the right (tapping the tool again closes it too).
  Widget _panelHeader(String title) {
    return Row(
      children: [
        // The panel's title uses the shared section-label style.
        Expanded(child: SectionLabel(title, bottomPadding: 0)),
        const Spacer(),
        // Close: hide this panel, keep everything else as it is.
        IconButton(
          icon: const Icon(Icons.close),
          tooltip: 'Close',
          onPressed: () => setState(() => _openPanel = null),
        ),
      ],
    );
  }

  // The Trim panel: which clip is being trimmed, plus the start/end
  // sliders. Dragging moves the local value; lifting the finger applies
  // it to the state (one undo step per drag — see the fields above).
  Widget _buildTrimPanel() {
    // The clip being trimmed.
    final selected = _state.selectedClip;
    // No selection (possible when the last clip was just deleted):
    // say so instead of showing dead sliders.
    if (selected == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _panelHeader('Trim'),
          const Text('Select a clip on the timeline first.'),
        ],
      );
    }
    // The clip's full source length in seconds (the sliders' maximum).
    final sourceSec = selected.sourceDuration.inMilliseconds / 1000;
    // The clip's MOVING length in seconds (the Split point
    // slider's maximum — the slider speaks the split offset's
    // own clock, and a split point lives inside the moving
    // part: a freeze tail is one held frame and holds nothing
    // to cut. The clip's full export length, hold included,
    // is what the status line and the timeline card show).
    final usedSec = selected.playedDuration.inMilliseconds / 1000;
    // The project's markers and the split point's position on
    // the project timeline (wave 34), for the Markers section
    // at the panel's foot.
    final markers = _state.project.markers;
    final splitAt = _state.splitPointTimelineSeconds;
    // The most height the panel content may take (the tall panels'
    // shared maths: the screen minus the fixed chrome, with a floor
    // so it never vanishes). The Ignore row below made this panel
    // tall enough to squeeze the preview to nothing on a short
    // screen, so — like Size and Audio — its content now sits in a
    // height-capped scroll view and the page itself never scrolls.
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('trim-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Trim'),
            // Which clip these sliders belong to.
            Text(
              'Selected: ${selected.fileName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 4),
            // Trim start: label with the live value, then its slider.
            Text('Start: ${formatDuration(
              Duration(milliseconds: (_trimStartSec * 1000).round()),
            )}'),
            Slider(
              value: _trimStartSec.clamp(0, sourceSec),
              min: 0,
              max: sourceSec,
              onChanged: (v) => setState(() => _trimStartSec = v),
              onChangeEnd: (v) => _state.setTrim(
                selected.id,
                trimStart: Duration(milliseconds: (v * 1000).round()),
              ),
            ),
            // Trim end: label with the live value, then its slider.
            Text('End: ${formatDuration(
              Duration(milliseconds: (_trimEndSec * 1000).round()),
            )}'),
            Slider(
              value: _trimEndSec.clamp(0, sourceSec),
              min: 0,
              max: sourceSec,
              onChanged: (v) => setState(() => _trimEndSec = v),
              onChangeEnd: (v) => _state.setTrim(
                selected.id,
                trimEnd: Duration(milliseconds: (v * 1000).round()),
              ),
            ),
            const SizedBox(height: 8),
            // Ignore / Restore: the clip's third state. Ignoring
            // keeps the clip on the timeline (dimmed, tagged) but
            // leaves it out of the export and the total length —
            // the state Cut Silences puts its silent pieces into.
            // One plain line says what the state means, then the
            // one button that flips it (one undo step either way).
            if (selected.ignored) ...[
              const Text(
                'This clip is ignored: it stays on the timeline, '
                'but it is left out of the export and the total '
                'length.',
              ),
              const SizedBox(height: 4),
              OutlinedButton.icon(
                onPressed: () => _state.setClipIgnored(selected.id, false),
                icon: const Icon(Icons.visibility),
                label: const Text('Restore clip'),
              ),
            ] else ...[
              const Text(
                'Ignore = keep this clip on the timeline but leave '
                'it out of the export.',
              ),
              const SizedBox(height: 4),
              OutlinedButton.icon(
                onPressed: () => _state.setClipIgnored(selected.id, true),
                icon: const Icon(Icons.visibility_off),
                label: const Text('Ignore clip'),
              ),
            ],
            const SizedBox(height: 12),
            // Play backwards (wave 53): the clip's used window
            // plays in reverse — picture and sound — in the
            // export. The Fix section's switch shape: a label
            // row with the switch, plain-words small print
            // under. Two more lines can stand under it, each
            // only while it is true: the length cap (backwards
            // holds the whole window in memory, so past
            // Clip.maxReversedLength of used window the switch
            // will not turn on — and a trim that grows a
            // backwards clip past the cap turns it back off,
            // see EditorState.setTrim), and the speed-curve
            // exclusion (the two cannot be on together —
            // turning this on retires the curve, the Speed
            // panel says the same from its side). An ignored
            // clip shows the switch too: the flag is stored,
            // moot while the clip is out of the export, and
            // restoring the clip brings the backwards play
            // with it.
            Row(
              children: [
                const Expanded(child: Text('Play backwards')),
                Switch(
                  // A key so tests can address this switch
                  // directly.
                  key: const ValueKey<String>('trim-play-backwards'),
                  value: selected.reversed,
                  // Past the cap the switch will not turn ON.
                  // (Turning OFF stays live: that state cannot
                  // be stored through the state, but the switch
                  // never traps the user in it if it appears.)
                  onChanged: !selected.reversed &&
                          selected.trimLength > Clip.maxReversedLength
                      ? null
                      : (v) => _state.setClipReversed(selected.id, v),
                ),
              ],
            ),
            const Text(
              'The used part plays in reverse — picture and '
              'sound — in the export.',
              style: TextStyle(fontSize: 12),
            ),
            if (selected.trimLength > Clip.maxReversedLength) ...[
              const SizedBox(height: 4),
              Text(
                'Playing backwards works on clips up to '
                '${Clip.maxReversedLength.inSeconds} seconds — '
                'this clip\u2019s used part is '
                '${selected.trimLength.inSeconds} seconds.',
                style: const TextStyle(fontSize: 12),
              ),
            ],
            if (selected.speedCurve != SpeedCurve.none) ...[
              const SizedBox(height: 4),
              const Text(
                'This clip has a speed curve. Turning Play '
                'backwards on takes the curve off — the two '
                'cannot be on together.',
                style: TextStyle(fontSize: 12),
              ),
            ],
            const SizedBox(height: 12),
            // Freeze the ending (wave 55): the clip's last
            // played picture holds still for the chosen length
            // at its end, the sound stopping for the hold (the
            // export pads silence — see the command builder).
            // Chips for the model's offered lengths
            // (Clip.freezeChoices); one tap is one undo step
            // (EditorState.setClipFreeze). The row shows on an
            // ignored clip too, like Play backwards above: the
            // choice is stored, moot while the clip is out of
            // the export, and restoring the clip brings the
            // freeze with it.
            const Text(
              'Freeze the ending',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            const Text(
              'The last picture holds still for this long at '
              'the clip\u2019s end. The sound stops during '
              'the hold.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final choice in Clip.freezeChoices)
                  ChoiceChip(
                    // A key so tests can address each chip.
                    key: ValueKey<String>(
                      'trim-freeze-${choice.inSeconds}',
                    ),
                    label: Text(
                      choice == Duration.zero
                          ? 'None'
                          : '${choice.inSeconds}s',
                    ),
                    selected: selected.freezeDuration == choice,
                    onSelected: (_) =>
                        _state.setClipFreeze(selected.id, choice),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            // Replace this clip's video (wave 57): swap the
            // clip's source file for another video while
            // everything the user did to the clip — its used
            // part, speed, backwards, freeze, fixes — stays
            // exactly as it is (EditorState.replaceClipSource).
            // Offered on an ignored clip too, like the rows
            // above: the source is a stored fact of the clip,
            // and restoring the clip brings it back over the
            // new file. The outcome line under the button says
            // what the last swap did — plainly, including when
            // the new video was shorter and the used part had
            // to be pulled in to fit.
            OutlinedButton.icon(
              // A key so tests can address this button directly.
              key: const ValueKey<String>('trim-replace-clip'),
              onPressed: _replaceClipVideo,
              icon: const Icon(Icons.swap_horiz),
              label: const Text('Replace this clip\u2019s video\u2026'),
            ),
            const SizedBox(height: 4),
            const Text(
              'Swap the video file but keep everything you did '
              'to this clip — its used part, speed and fixes '
              'stay.',
              style: TextStyle(fontSize: 12),
            ),
            if (_replaceMessage.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                _replaceMessage,
                style: const TextStyle(fontSize: 12),
              ),
            ],
            const SizedBox(height: 12),
            // Copy this clip (wave 61): an exact duplicate of
            // this clip lands immediately after it on the
            // timeline — same video, same used part, every
            // setting it carries — and the selection moves
            // onto the copy, so the user is working on the new
            // one (EditorState.copyClip). One tap is one undo
            // step: Undo takes the copy back off. Offered on
            // an ignored clip too, like the rows above: the
            // copy carries the ignored flag honestly with
            // everything else.
            OutlinedButton.icon(
              // A key so tests can address this button
              // directly.
              key: const ValueKey<String>('trim-copy-clip'),
              onPressed: () => _state.copyClip(selected.id),
              icon: const Icon(Icons.content_copy),
              label: const Text('Copy this clip'),
            ),
            const SizedBox(height: 4),
            const Text(
              'An exact copy of this clip lands right after '
              'it on the timeline, with all its settings.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 12),
            // Layout (wave 67): the Clipper layout bake — the
            // clip's whole file re-made as a tall 1080x1920
            // video, facecam on top, gameplay below, over a
            // blurred copy of the frame. Like Replace above it
            // is a BAKE: a new file takes the clip's place
            // (one undo step), the kept window and every edit
            // riding through. The button opens the setup
            // sheet (the facecam box over the frame); the
            // outcome line stands under the button, in the
            // Replace habit. Offered on an ignored clip too,
            // like the rows above: the bake is about the
            // clip's file, not its place in the export.
            OutlinedButton.icon(
              // A key so tests can address this button
              // directly.
              key: const ValueKey<String>('trim-layout'),
              onPressed: _layoutBusy ? null : _openLayoutSheet,
              icon: const Icon(Icons.view_agenda_outlined),
              label: const Text('Layout\u2026'),
            ),
            const SizedBox(height: 4),
            const Text(
              'Re-make this clip tall for streaming: the '
              'camera picture on top, the game below.',
              style: TextStyle(fontSize: 12),
            ),
            // While a bake runs, its progress line stands
            // here (the button above is disabled meanwhile).
            if (_layoutBusy) ...[
              const SizedBox(height: 4),
              const Text('Making the layout\u2026'),
            ],
            // The last bake's outcome, in plain words (the
            // Replace message's habit): the made line, or the
            // refusal/failure's own words.
            if (_layoutMessage.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(_layoutMessage),
            ],
            const SizedBox(height: 12),
            // Person Cutout (wave 73): the person in this
            // clip is kept and the background behind them is
            // replaced — the scene blurred, one flat colour,
            // or another photo — read on the phone itself by
            // ML Kit, nothing uploaded. Unlike Layout above,
            // the bake does NOT take this clip's place: its
            // result is a NEW clip landed right after this
            // one (one undo step), made from this clip's used
            // window only. The button opens the setup sheet
            // (the background choice, the limits for this
            // window, the live progress and Cancel); the
            // outcome line stands under the button, in the
            // Layout habit. Offered on an ignored clip too,
            // like the rows above: the bake is about the
            // clip's file, not its place in the export.
            OutlinedButton.icon(
              // A key so tests can address this button
              // directly.
              key: const ValueKey<String>('trim-cutout'),
              onPressed: _cutoutBusy ? null : _openCutoutSheet,
              icon: const Icon(Icons.content_cut),
              label: const Text('Person Cutout\u2026'),
            ),
            const SizedBox(height: 4),
            const Text(
              'Keep the person, replace the background: the '
              'scene blurred, one colour, or another photo. '
              'A new clip is added; this clip is not changed.',
              style: TextStyle(fontSize: 12),
            ),
            // While a bake runs, its progress line stands
            // here (the button above is disabled meanwhile;
            // the sheet itself carries the live progress).
            if (_cutoutBusy) ...[
              const SizedBox(height: 4),
              const Text('Making the cutout\u2026'),
            ],
            // The last bake's outcome, in plain words: the
            // made line, the cancelled line, or the
            // refusal/failure's own words.
            if (_cutoutMessage.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                _cutoutMessage,
                key: const ValueKey<String>('trim-cutout-message'),
              ),
            ],
            const SizedBox(height: 12),
            // 3D Photo Scene (wave 79): this clip's first
            // frame becomes a short film of its own — a
            // camera moving over the picture (presets or
            // the user's own keyframe views), with the
            // Person Cutout's layers travelling at
            // different rates when a person stands in the
            // frame, animated light, and a colour look.
            // Like the Cutout above, the bake does NOT
            // take this clip's place: its result is a NEW
            // clip landed right after this one (one undo
            // step), over this clip's used window's length.
            // The button opens the setup sheet (the camera,
            // the depth, the light, the limits for this
            // window, the live progress and Cancel); the
            // outcome line stands under the button, in the
            // Cutout habit.
            OutlinedButton.icon(
              // A key so tests can address this button
              // directly.
              key: const ValueKey<String>('trim-scene'),
              onPressed: _sceneBusy ? null : _openSceneSheet,
              icon: const Icon(Icons.view_in_ar),
              label: const Text('3D Photo Scene\u2026'),
            ),
            const SizedBox(height: 4),
            const Text(
              'Film this clip\u2019s first frame: a moving '
              'camera, depth when a person stands in it, '
              'light and a colour look. A new clip is '
              'added; this clip is not changed.',
              style: TextStyle(fontSize: 12),
            ),
            // While a bake runs, its progress line stands
            // here (the button above is disabled meanwhile;
            // the sheet itself carries the live progress).
            if (_sceneBusy) ...[
              const SizedBox(height: 4),
              const Text('Making the scene\u2026'),
            ],
            // The last bake's outcome, in plain words: the
            // made line, the cancelled line, or the
            // refusal/failure's own words.
            if (_sceneMessage.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                _sceneMessage,
                key: const ValueKey<String>('trim-scene-message'),
              ),
            ],
            const SizedBox(height: 12),
            // Make Clips (wave 80): this clip's whole
            // SOURCE video is mined for its strongest
            // moments — loudness peaks joined with the
            // speech recogniser's words — and the moments
            // the user ticks become 9:16 clips with their
            // title and word-by-word captions, each landed
            // as a NEW clip right after this one (one undo
            // step each). The button opens the sheet (the
            // list comes first — nothing renders before a
            // tick); the outcome line stands under the
            // button, in the Scene habit.
            OutlinedButton.icon(
              // A key so tests can address this button
              // directly.
              key: const ValueKey<String>('trim-direct-clips'),
              onPressed:
                  _directClipsBusy ? null : _openDirectClipsSheet,
              icon: const Icon(Icons.content_cut),
              label: const Text('Make Clips\u2026'),
            ),
            const SizedBox(height: 4),
            const Text(
              'Find this video\u2019s strongest moments and '
              'turn the ones you pick into short 9:16 '
              'clips with titles and captions. New clips '
              'are added; this clip is not changed.',
              style: TextStyle(fontSize: 12),
            ),
            // While the sheet stands, its progress line
            // stands here (the button above is disabled
            // meanwhile; the sheet itself carries the
            // live progress).
            if (_directClipsBusy) ...[
              const SizedBox(height: 4),
              const Text('Finding moments\u2026'),
            ],
            // The last visit's outcome, in plain words.
            if (_directClipsMessage.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                _directClipsMessage,
                key: const ValueKey<String>('trim-direct-clips-message'),
              ),
            ],
            // Export this clip (wave 14): the one clip rendered on
            // its own — its trim, speed, effect and Voice Fix
            // under the project's colours and canvas — saved to
            // the Gallery like an export. It is offered only for
            // a clip that takes part in the project: an ignored
            // clip's section above is about restoring it, and
            // exporting a piece the user has set aside would
            // contradict the state they put it in. The render
            // reports in the Export panel, like every export.
            if (!selected.ignored) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                // A key so tests can address this button directly.
                key: const ValueKey<String>('export-this-clip'),
                onPressed: _exporting ? null : _exportSelectedClip,
                icon: const Icon(Icons.movie_outlined),
                label: const Text('Export this clip'),
              ),
              const SizedBox(height: 4),
              // What rides along and what does not, in plain
              // words, printed before the export happens.
              const Text(
                'Just this clip, with its own fixes and the '
                'project\u2019s colours. Title, sticker and music '
                'are not included.',
                style: TextStyle(fontSize: 12),
              ),
            ],
            const SizedBox(height: 12),
            // Split point (wave 34): where the Split tool will
            // cut this clip. The slider speaks the clip's own
            // export time — the same offset splitClip takes —
            // and starts at the middle, where Split has always
            // cut. Lifting the finger stores the point in the
            // state, which SNAPS it onto a marker within reach
            // (EditorState.setSplitOffset); the slider then
            // shows the snapped position, so the user sees the
            // thumb land on the marker.
            Text('Split point: ${formatClock(
              Duration(milliseconds: (_splitPointSec * 1000).round()),
            )}'),
            Slider(
              // A key so tests can address this slider directly.
              key: const ValueKey<String>('split-point-slider'),
              value: _splitPointSec.clamp(0, usedSec),
              min: 0,
              max: usedSec > 0 ? usedSec : 1,
              onChangeStart: (_) => _splitDragging = true,
              onChanged: (v) => setState(() => _splitPointSec = v),
              onChangeEnd: (v) {
                // The drag is over: the mirror may write back
                // the (possibly snapped) stored value again.
                _splitDragging = false;
                _state.setSplitOffset(
                  Duration(milliseconds: (v * 1000).round()),
                );
              },
            ),
            const SizedBox(height: 8),
            // Markers (wave 34): the project's bookmarks for
            // cuts. "Add marker" drops one at the split point
            // above — converted to the project timeline by the
            // state — each row names its moment, tapping a row
            // moves the split point onto it, and its ✕ takes it
            // off. An ignored clip occupies no timeline, so it
            // cannot add a marker (the rows still list, move
            // and delete as usual).
            const Text(
              'Markers',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            // The empty state, in plain words: what markers are
            // and what they do to Split.
            if (markers.isEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 4),
                child: Text(
                  'Markers are bookmarks for your cuts. '
                  'Split snaps to them.',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            OutlinedButton.icon(
              // A key so tests can address this button directly.
              key: const ValueKey<String>('add-marker'),
              onPressed: selected.ignored
                  ? null
                  : () {
                      // The split point's place on the timeline.
                      final at = _state.splitPointTimelineSeconds;
                      if (at != null) _state.addMarker(at);
                    },
              icon: const Icon(Icons.bookmark_add_outlined),
              label: const Text('Add marker'),
            ),
            // One row per marker, in timeline order.
            for (var i = 0; i < markers.length; i++)
              _buildMarkerRow(i, markers[i], splitAt),
          ],
        ),
      ),
    );
  }

  // One marker's row in the Trim panel's Markers section: its
  // moment as a clock position (m:ss.s — formatClock), the
  // whole row tappable to move the split point onto the marker,
  // and a ✕ that removes it. The row the split point currently
  // sits on wears the accent, so the user can see which
  // bookmark Split is aimed at.
  Widget _buildMarkerRow(int index, double seconds, double? splitAt) {
    // The theme accent, for the on-the-point highlight.
    final accent = Theme.of(context).colorScheme.primary;
    // This marker is where the split point currently sits.
    final isSplitPoint =
        splitAt != null && (seconds - splitAt).abs() <= 0.001;
    return InkWell(
      // A key so tests can address this row directly.
      key: ValueKey<String>('marker-row-$index'),
      onTap: () => _state.moveSplitPointToMarker(seconds),
      child: Row(
        children: [
          // The moment, as a clock position.
          Expanded(
            child: Text(
              formatClock(
                Duration(milliseconds: (seconds * 1000).round()),
              ),
              style: TextStyle(
                fontWeight:
                    isSplitPoint ? FontWeight.w700 : FontWeight.w400,
                color: isSplitPoint ? accent : null,
              ),
            ),
          ),
          // Remove: takes this marker off the project.
          IconButton(
            // A key so tests can address this button directly.
            key: ValueKey<String>('marker-delete-$index'),
            icon: const Icon(Icons.close, size: 18),
            tooltip: 'Remove marker',
            visualDensity: VisualDensity.compact,
            onPressed: () => _state.removeMarker(seconds),
          ),
        ],
      ),
    );
  }

  // The Size panel: the canvas shape choices as big tappable
  // buttons, and under them the Background row — what fills the
  // space a clip does not cover when its shape differs from the
  // canvas (black bars / the clip itself blurred / a flat colour),
  // with one plain line saying what the chosen fill does. The
  // Background row made this a tall panel, so it gets the capped
  // scroll view the other tall panels use: on a short screen its
  // lower rows scroll a little instead of overflowing.
  Widget _buildSizePanel() {
    // The project's background choice, for the row + the line.
    final background = _state.project.background;
    // The most height the panel content may take (the tall
    // panels' shared maths: the screen minus the fixed chrome,
    // with a floor so it never vanishes).
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('size-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Video size'),
            // The four canvas shapes, labelled the way beginners
            // say them.
            SegmentedButton<CanvasPreset>(
              segments: const [
                ButtonSegment(
                    value: CanvasPreset.portrait916, label: Text('9:16')),
                ButtonSegment(
                    value: CanvasPreset.landscape169, label: Text('16:9')),
                ButtonSegment(
                    value: CanvasPreset.square11, label: Text('1:1')),
                ButtonSegment(
                    value: CanvasPreset.original, label: Text('Original')),
              ],
              selected: {_state.project.canvas},
              onSelectionChanged: (s) => _state.setCanvas(s.first),
            ),
            const SizedBox(height: 10),
            // The Background choice (the shared row: fills +
            // swatches — the My Brand colours join the swatches
            // when the kit holds any).
            BackgroundRow(
              background: background,
              onChanged: _state.setBackground,
              brandColours: _brandKit.colours,
            ),
            const SizedBox(height: 6),
            // What the chosen fill does, in plain words.
            Text(
              switch (background.fill) {
                BackgroundFill.black =>
                  'Clips that do not fill the shape get black bars.',
                BackgroundFill.blur =>
                  'The empty space is filled with a blurred copy of '
                      'each clip.',
                BackgroundFill.colour =>
                  'The empty space is filled with this colour.',
              },
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  // The Filters panel: the project's colour look as a VISUAL
  // library (the library wave — the owner rejected the old text
  // chips as dead-looking, and his CapCut screenshots set the
  // presentation). A 3-column grid of preset tiles: each tile is
  // the SELECTED clip's own frame with that preset applied (rendered
  // by the filter preview service), the preset's name on a bar at
  // the tile's bottom, rounded corners, and an accent outline on
  // the applied one. The FIRST tile is "None" — a plain dark tile
  // with a no-entry mark — and tapping it clears the grade (preset
  // or LUT, plus intensity) in one step. The LAST tile is the LUT
  // slot: "Add LUT" while no LUT is loaded (tapping it picks a
  // .cube file), and the loaded LUT's own tile — its frame graded
  // by the LUT itself, its name on the bar — while one is. Under
  // the grid: the Intensity slider (while a grade is chosen) and
  // the eleven adjustment sliders, which follow the trim sliders'
  // habit — they move locally while dragging and land in the state
  // when the finger lifts, so one drag is one undo step. Reset
  // returns the sliders to neutral and keeps the grade.
  //
  // This is the tallest panel of all, so — like Text and Audio —
  // its content sits in a height-capped scroll view: on a short
  // screen the panel's own lower rows scroll a little instead of
  // overflowing the fixed editor column (the small-screen tests
  // guard exactly that).
  Widget _buildFiltersPanel() {
    // The look currently stored on the project (the tiles read it
    // directly; the sliders read the local drag values).
    final look = _state.project.filter;
    // The project's Fix shelf: its chain (null when no fix
    // applies) and a short tag naming it, for the preview wiring
    // below — while a fix is on, every tile's preview must show
    // the FIXED picture graded, and its cache key must say so, or
    // a tile would keep showing the unfixed frame it rendered
    // before the fix was set.
    final fixChain = _state.project.fix.ffmpegChain;
    final fixTag = fixChain == null ? '' : _fixTagFor(fixChain);
    // The Before/After compare strip's chain (wave 56): the
    // project's CURRENT look composed exactly as the Scopes
    // section composes it — the fix ahead of the look's full
    // chain — or null when neither applies (the strip's graded
    // picture is then the plain frame itself).
    final compareParts = <String>[?fixChain, ?look.ffmpegChain];
    final compareChain =
        compareParts.isEmpty ? null : compareParts.join(',');
    // The theme accent, used to outline the applied preset tile.
    final accent = Theme.of(context).colorScheme.primary;
    // The clip whose frame the previews grade (the selected one;
    // null on an empty timeline — the tiles then show names only).
    final clip = _state.selectedClip;
    // The most height the panel content may take: the screen minus
    // the fixed chrome around it (header, timeline, status line,
    // tool line and margins), with a floor so it never vanishes
    // (the same maths as the Text and Audio panels).
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('filters-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Filters'),
            // Polish at the very top (wave 50): the one-tap
            // finish is the first thing a beginner should meet
            // in this panel — one tap, plain words, no sliders
            // to hunt through.
            _buildPolishSection(),
            // The Fix section next: fixes clean the footage
            // before any look is laid over it, and the panel's
            // order says so (the panel-order law from the
            // teardowns: fix, then look).
            _buildFixSection(),
            // The Before/After compare (wave 56): the selected
            // clip's frame under the look the project has NOW,
            // standing with the panel's preview pictures (the
            // tiles below), with its hold-to-see-the-original
            // button on it. Only with a clip — without one there
            // is no frame to compare.
            if (clip != null)
              _FilterCompareStrip(
                clip: clip,
                previews: _filterPreviews,
                gradeChain: compareChain,
              ),
            // Save this frame as a photo (wave 58): the strip
            // above is where the user judges the picture, so
            // the button stands directly under it, in the same
            // section flow. It does not live INSIDE the strip:
            // the strip's contract is preview-only (a clip, the
            // preview service, a chain), while a save needs the
            // project, the playhead and the Gallery — all of
            // which live here in the screen. The render bakes
            // the project's look at the EXPORT's intensity
            // reading (the frame service composes it), and the
            // photo lands in the Pictures/Editor album.
            if (clip != null) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                // A key so tests can address this button.
                key: const ValueKey<String>('filters-save-frame'),
                onPressed: _savingFrame ? null : _saveFrameAsPhoto,
                icon: const Icon(Icons.add_a_photo_outlined),
                label: const Text('Save this frame as a photo'),
              ),
              const SizedBox(height: 4),
              const Text(
                'Saves the frame the preview is showing, with '
                'this look on it, as a photo in your Pictures.',
                style: TextStyle(fontSize: 12),
              ),
              if (_frameSaveMessage.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  _frameSaveMessage,
                  // A key so tests can address the outcome line.
                  key: const ValueKey<String>(
                      'filters-save-frame-message'),
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ],
            // The preset library: one tile per grade in a 3-column
            // grid, plus ONE more tile after them — the LUT slot.
            // The grid itself never scrolls (shrink-wrapped,
            // physics off) — the panel's capped scroll view above
            // does all the moving, so the page still never scrolls.
            SizedBox(
              // A key so tests can address the library directly.
              key: const ValueKey<String>('filter-presets'),
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate:
                    const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  // Square tiles, CapCut style.
                  childAspectRatio: 1,
                ),
                itemCount: VideoFilterPreset.values.length + 1,
                itemBuilder: (context, index) {
                  // The last tile is the LUT slot, not a preset.
                  if (index == VideoFilterPreset.values.length) {
                    return _FilterLutTile(
                      clip: clip,
                      previews: _filterPreviews,
                      // The loaded LUT's chain + a cache key from
                      // its stored file's name (unique per import,
                      // so two LUTs never share a preview), or
                      // null while no LUT is loaded. While a fix
                      // is on, the fix chain rides AHEAD of the
                      // LUT's (the tile then previews the fixed
                      // picture graded, like the export) and the
                      // key carries the fix's tag, so the unfixed
                      // preview is never reused.
                      chain: fixChain == null || look.lutChain == null
                          ? look.lutChain
                          : '$fixChain,${look.lutChain}',
                      cacheKey: look.lutPath == null
                          ? ''
                          : '${look.lutPath!.split('/').last}'
                              '${fixTag.isEmpty ? '' : '_fix$fixTag'}',
                      lutName: look.hasLut ? look.lutName : null,
                      isSelected: look.hasLut,
                      accent: accent,
                      // Tapping picks a .cube file — the first
                      // load, or a replacement for the loaded one.
                      onTap: _pickLut,
                    );
                  }
                  // The preset this tile stands for.
                  final preset = VideoFilterPreset.values[index];
                  return _FilterPresetTile(
                    preset: preset,
                    clip: clip,
                    previews: _filterPreviews,
                    // The fix wiring: while a fix is on, the tile
                    // previews the preset ON the fixed picture
                    // (null prefix = the plain preset route, as
                    // always).
                    chainPrefix: fixChain,
                    previewTag: fixTag,
                    // A preset tile is the applied grade only when
                    // no LUT holds the slot (the state keeps the
                    // two exclusive, so this is belt and braces).
                    isSelected: !look.hasLut && preset == look.preset,
                    accent: accent,
                    onTap: () =>
                        preset == VideoFilterPreset.none
                            // The None tile clears the whole grade:
                            // preset or LUT, AND intensity, one
                            // undo step.
                            ? _state.clearFilterPreset()
                            : _state.setFilterPreset(preset),
                  );
                },
              ),
            ),
            // My Looks: the user's own saved grades, under the
            // preset library (its own builder, below). The fix
            // wiring rides along: a saved look's preview must
            // also show the fixed picture while a fix is on.
            _buildMyLooksSection(
              look: look,
              clip: clip,
              accent: accent,
              fixChain: fixChain,
              fixTag: fixTag,
            ),
            // My Setups: the user's own saved look-and-sound
            // setups, directly under My Looks (its own builder,
            // below) — the shelf family sits together: a look
            // recalls the grade, a setup recalls the grade AND
            // the fix, joins, title style, sticker, caption
            // style and sound choices around it.
            _buildMySetupsSection(),
            // Intensity: how strongly the chosen grade applies.
            // Only shown while a graded branch exists (a preset or
            // LUT, or a Character dose — the branch is what it
            // strengthens) — with no branch there is nothing for it
            // to strengthen, and a slider that does nothing reads
            // as a bug (the Audio panel's lesson).
            if (look.gradedChain != null) ...[
              const SizedBox(height: 4),
              _filterSlider(
                label: 'Intensity',
                value: _fltIntensity,
                min: 0,
                max: 100,
                divisions: 100,
                format: (v) => '${v.round()}%',
                onChanged: (v) => setState(() => _fltIntensity = v),
                onChangeEnd: (v) => _state.setFilterIntensity(v / 100),
              ),
            ],
            // Character: the second dose beside Intensity — a
            // fixed bundle of fade (lifted blacks), a contrast
            // tilt and film grain, riding INSIDE the grade. Always
            // shown: it needs no preset, because on its own it IS
            // a look (the faded-film finish).
            _filterSlider(
              label: 'Character',
              value: _fltCharacter,
              min: 0,
              max: 100,
              divisions: 100,
              format: (v) => '${v.round()}%',
              onChanged: (v) => setState(() => _fltCharacter = v),
              onChangeEnd: (v) => _state.setFilterCharacter(v / 100),
            ),
            const SizedBox(height: 4),
            // Brightness slider row (-0.3..0.3, neutral 0).
            _filterSlider(
              label: 'Brightness',
              value: _fltBrightness,
              min: FilterSettings.brightnessMin,
              max: FilterSettings.brightnessMax,
              divisions: 60,
              onChanged: (v) => setState(() => _fltBrightness = v),
              onChangeEnd: (v) =>
                  _state.setFilterAdjustments(brightness: v),
            ),
            // Contrast slider row (0.7..1.5, neutral 1).
            _filterSlider(
              label: 'Contrast',
              value: _fltContrast,
              min: FilterSettings.contrastMin,
              max: FilterSettings.contrastMax,
              divisions: 80,
              onChanged: (v) => setState(() => _fltContrast = v),
              onChangeEnd: (v) => _state.setFilterAdjustments(contrast: v),
            ),
            // Saturation slider row (0..2, neutral 1).
            _filterSlider(
              label: 'Saturation',
              value: _fltSaturation,
              min: FilterSettings.saturationMin,
              max: FilterSettings.saturationMax,
              divisions: 200,
              onChanged: (v) => setState(() => _fltSaturation = v),
              onChangeEnd: (v) =>
                  _state.setFilterAdjustments(saturation: v),
            ),
            // Highlights slider row (-100..+100, neutral 0): the
            // tone curve's bright end — up brightens the bright
            // parts, down darkens them; the shadows stay put.
            _filterSlider(
              label: 'Highlights',
              value: _fltHighlights,
              min: FilterSettings.highlightsMin,
              max: FilterSettings.highlightsMax,
              divisions: 200,
              format: (v) => '${v.round()}',
              onChanged: (v) => setState(() => _fltHighlights = v),
              onChangeEnd: (v) =>
                  _state.setFilterAdjustments(highlights: v),
            ),
            // Shadows slider row (-100..+100, neutral 0): the
            // tone curve's dark end — up lifts the dark parts,
            // down deepens them; the highlights stay put.
            _filterSlider(
              label: 'Shadows',
              value: _fltShadows,
              min: FilterSettings.shadowsMin,
              max: FilterSettings.shadowsMax,
              divisions: 200,
              format: (v) => '${v.round()}',
              onChanged: (v) => setState(() => _fltShadows = v),
              onChangeEnd: (v) =>
                  _state.setFilterAdjustments(shadows: v),
            ),
            // Sharpen slider row (0..100, off at 0).
            _filterSlider(
              label: 'Sharpen',
              value: _fltSharpen,
              min: FilterSettings.sharpenMin,
              max: FilterSettings.sharpenMax,
              divisions: 100,
              format: (v) => '${v.round()}',
              onChanged: (v) => setState(() => _fltSharpen = v),
              onChangeEnd: (v) =>
                  _state.setFilterAdjustments(sharpen: v),
            ),
            // Warmth slider row (-50 cool .. +50 warm, neutral 0).
            _filterSlider(
              label: 'Warmth',
              value: _fltWarmth,
              min: FilterSettings.warmthMin,
              max: FilterSettings.warmthMax,
              divisions: 100,
              format: (v) => '${v.round()}',
              onChanged: (v) => setState(() => _fltWarmth = v),
              onChangeEnd: (v) => _state.setFilterAdjustments(warmth: v),
            ),
            // Tint slider row (-100 green .. +100 magenta, neutral
            // 0): warmth's twin axis — the green↔magenta balance.
            _filterSlider(
              label: 'Tint',
              value: _fltTint,
              min: FilterSettings.tintMin,
              max: FilterSettings.tintMax,
              divisions: 200,
              format: (v) => '${v.round()}',
              onChanged: (v) => setState(() => _fltTint = v),
              onChangeEnd: (v) => _state.setFilterAdjustments(tint: v),
            ),
            // The Levels trio (wave 22): the classic levels tool
            // at the end of the slider list — its chain stage runs
            // FIRST in the adjust chain (it sets the range the
            // other sliders then work on; see the model). The
            // sliders step in whole numbers, like the denoise dose.
            // Black point slider row (-100..+100, neutral 0): up
            // lifts the blacks, down crushes the shadows to black.
            _filterSlider(
              label: 'Black point',
              value: _fltBlackPoint,
              min: FilterSettings.blackPointMin.toDouble(),
              max: FilterSettings.blackPointMax.toDouble(),
              divisions: 200,
              format: (v) => '${v.round()}',
              onChanged: (v) => setState(() => _fltBlackPoint = v),
              onChangeEnd: (v) => _state.setFilterAdjustments(
                  blackPoint: v.round()),
            ),
            // Midtones slider row (-100..+100, neutral 0): the
            // levels gamma — up lifts the middle tones, down
            // deepens them; the ends stay put.
            _filterSlider(
              label: 'Midtones',
              value: _fltMidtones,
              min: FilterSettings.midtonesMin.toDouble(),
              max: FilterSettings.midtonesMax.toDouble(),
              divisions: 200,
              format: (v) => '${v.round()}',
              onChanged: (v) => setState(() => _fltMidtones = v),
              onChangeEnd: (v) =>
                  _state.setFilterAdjustments(midtones: v.round()),
            ),
            // White point slider row (-100..+100, neutral 0): up
            // makes brights reach white sooner, down pulls the
            // near-whites down (the blown-highlight rescue).
            _filterSlider(
              label: 'White point',
              value: _fltWhitePoint,
              min: FilterSettings.whitePointMin.toDouble(),
              max: FilterSettings.whitePointMax.toDouble(),
              divisions: 200,
              format: (v) => '${v.round()}',
              onChanged: (v) => setState(() => _fltWhitePoint = v),
              onChangeEnd: (v) => _state.setFilterAdjustments(
                  whitePoint: v.round()),
            ),
            // Reset: sliders back to neutral; greyed out when they
            // already are (judged on the stored look, not the drag
            // values).
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: look.adjustIsNeutral
                    ? null
                    : () => _state.resetFilterAdjustments(),
                child: const Text('Reset sliders'),
              ),
            ),
            // Scopes LAST (wave 22): the measurement of everything
            // above — the pro editors' colour scopes, reading the
            // graded frame of the clip the previews use.
            _buildScopesSection(clip: clip, look: look, fixChain: fixChain),
          ],
        ),
      ),
    );
  }

  // The Filters panel's Scopes section (wave 22): three pro colour
  // scopes — Histogram, Waveform, Vectorscope — computed from the
  // preview frame of the selected clip (or the first clip) AFTER
  // the project's grade is applied, so they measure the picture
  // the export will produce. A three-way switch picks the scope;
  // the picture under it refreshes on its own when the selection
  // or the grade changes (the service's disk cache makes repeats
  // free). Scopes only MEASURE: nothing here touches the project,
  // and the small print says so.
  Widget _buildScopesSection({
    required Clip? clip,
    required FilterSettings look,
    required String? fixChain,
  }) {
    // The clip the scopes read: the selected one, or the first
    // clip when nothing is selected (a fresh timeline selects
    // nothing until a card is tapped).
    final scopeClip =
        clip ?? (_state.project.clips.isEmpty ? null : _state.project.clips.first);
    // The grade chain the scope frame runs through, composed
    // exactly as the export composes a segment's picture: the fix
    // chain ahead of the look's full chain. Null = no grade — the
    // scope then reads the plain frame. (At partial intensity the
    // export blends the grade with the original; the scope reads
    // the grade at full strength, the same simplification the
    // preset tiles' previews make.)
    final parts = <String>[
      ?fixChain,
      ?look.ffmpegChain,
    ];
    final gradeChain = parts.isEmpty ? null : parts.join(',');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Air between the Reset row and this section.
        const SizedBox(height: 14),
        // The section's title, in the My Looks section's style.
        const Text(
          'Scopes',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        // What the section is, in one plain line — including the
        // honest limit: scopes measure, they never change anything.
        const Text(
          'Check the light and colour of the clip you are grading. '
          'Scopes only measure — they never change your video.',
          style: TextStyle(fontSize: 12),
        ),
        const SizedBox(height: 8),
        // The three-way scope switch.
        SegmentedButton<ScopeKind>(
          key: const ValueKey<String>('scope-switch'),
          segments: [
            for (final kind in ScopeKind.values)
              ButtonSegment<ScopeKind>(
                value: kind,
                label: Text(kind.label),
              ),
          ],
          selected: {_scopeKind},
          onSelectionChanged: (picked) =>
              setState(() => _scopeKind = picked.first),
        ),
        const SizedBox(height: 8),
        // The scope picture itself (its own loading widget, the
        // preset tiles' pattern): the graded frame's scope, or
        // the scope's name while it renders / when it cannot.
        if (scopeClip == null)
          const Text(
            'Add a clip to see its scopes.',
            style: TextStyle(fontSize: 12),
          )
        else
          _ScopeView(
            clip: scopeClip,
            kind: _scopeKind,
            gradeChain: gradeChain,
            scopes: _scopes,
          ),
      ],
    );
  }

  // A short stable tag naming one fix chain, for preview cache
  // keys: the same DJB2 walk the saved-look keys use (start 5381,
  // hash*33 + unit, 32 bits), so two different fixes never share
  // a tile preview and one fix always maps to one tag.
  String _fixTagFor(String chain) {
    // DJB2 over the chain's own text.
    var hash = 5381;
    for (final unit in chain.codeUnits) {
      hash = ((hash * 33) + unit) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16);
  }

  // The Filters panel's Polish section (wave 50), at the very
  // top of the panel: the one-tap finish — a button that lands
  // the fixed recipe of models/polish_recipe.dart (a Bright
  // Clean look, a little sharpen, a touch of warmth, the
  // flicker fix, even sound) as ONE undo step, after a confirm
  // sheet that lists the changes in plain words (see
  // _confirmPolish). The result line under the button says
  // what the last polish added, in the recipe's own words.
  Widget _buildPolishSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The section's title, in the My Looks section's style.
        const Text(
          'Polish',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        // What the button does, in one plain line — including
        // the promise that the user's own work is not touched.
        const Text(
          'Make it look finished — one tap. A bright clean '
          'look, a little sharpening and even sound are added '
          'together. Your clips, words and music stay as they '
          'are.',
          style: TextStyle(fontSize: 12),
        ),
        const SizedBox(height: 8),
        // The one tap itself: a filled button, the panel's
        // most prominent control — this is the door a beginner
        // should find without hunting.
        FilledButton.icon(
          key: const ValueKey<String>('polish-button'),
          onPressed: () => unawaited(_confirmPolish()),
          icon: const Icon(Icons.auto_fix_high, size: 18),
          label: const Text('Polish it'),
        ),
        // The result line: what the last polish added, shown
        // once one has landed (the My Looks message habit).
        if (_polishMessage.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            _polishMessage,
            key: const ValueKey<String>('polish-message'),
            style: const TextStyle(fontSize: 12),
          ),
        ],
        // Air between the Polish section and the Fix section.
        const SizedBox(height: 14),
      ],
    );
  }

  // The Filters panel's Fix section, near the panel's top
  // (under Polish): the cleaning stage that runs before
  // every look — a Denoise slider
  // and two switches, each with its plain-words small print. Every
  // control lands in the state as ONE undo step (the slider on
  // drag end, the switches on the flip), like the rest of the
  // panel. The section always shows: a fix is footage care, not a
  // look, so it never waits for a preset to exist.
  Widget _buildFixSection() {
    // The fix currently stored on the project.
    final fix = _state.project.fix;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The section's title, in the My Looks section's style.
        const Text(
          'Fix',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        // What the section is, in one plain line — including the
        // order law: these run before any look.
        const Text(
          'Clean the picture first. These run before any filter '
          'or look you pick below.',
          style: TextStyle(fontSize: 12),
        ),
        const SizedBox(height: 4),
        // Denoise: grain and speckle from low light or old
        // footage, softened by the model's hqdn3d chain. The
        // slider moves the local value freely; the dose lands in
        // the state (as an int) when the finger lifts.
        _filterSlider(
          label: 'Denoise',
          value: _fltDenoise,
          min: FixSettings.denoiseMin.toDouble(),
          max: FixSettings.denoiseMax.toDouble(),
          divisions: 100,
          format: (v) => '${v.round()}',
          onChanged: (v) => setState(() => _fltDenoise = v),
          onChangeEnd: (v) =>
              _state.setFix(fix.copyWith(denoise: v.round())),
        ),
        // Auto light & colour: the normalize stage, with its
        // exact small print — what it does, in the words a first
        // user can act on.
        Row(
          children: [
            const Expanded(child: Text('Auto light & colour')),
            Switch(
              value: fix.autoLight,
              onChanged: (v) =>
                  _state.setFix(fix.copyWith(autoLight: v)),
            ),
          ],
        ),
        const Text(
          'Balances dark and bright on its own. It looks at each '
          'picture and stretches the light to fit.',
          style: TextStyle(fontSize: 12),
        ),
        const SizedBox(height: 6),
        // Fix old-video flicker: the deflicker stage (video
        // only — the photo panel has no such row, a still has no
        // flicker), with its small print.
        Row(
          children: [
            const Expanded(child: Text('Fix old-video flicker')),
            Switch(
              value: fix.fixFlicker,
              onChanged: (v) =>
                  _state.setFix(fix.copyWith(fixFlicker: v)),
            ),
          ],
        ),
        const Text(
          'For shaky brightness in old clips.',
          style: TextStyle(fontSize: 12),
        ),
        // Air between the Fix section and the preset library.
        const SizedBox(height: 14),
      ],
    );
  }

  // The Filters panel's "My Looks" section: the user's own saved
  // grades — a save button over the shelf of tiles, in the preset
  // grid's own shape (same columns, same tile, live previews
  // graded by each look's own recipe). A look is a RECIPE: tapping
  // a tile sets the whole FilterSettings in one undo step, and
  // the sliders below stay live afterwards. The shelf's cap is
  // printed under the button, and a gone-LUT apply is named in
  // the message line under the tiles (see _applySavedLook).
  Widget _buildMyLooksSection({
    required FilterSettings look,
    required Clip? clip,
    required Color accent,
    // The fix wiring from the panel: the active fix's chain (null
    // when no fix applies) and its preview tag, handed to each
    // tile so its preview shows the fixed picture graded.
    String? fixChain,
    String fixTag = '',
  }) {
    // Whether the current grade is worth saving at all: a fully
    // neutral grade (no preset, no LUT, no Character, no
    // adjustments) has no filter chain — saving it would store a
    // look that does nothing.
    final canSave = look.ffmpegChain != null;
    // The project's filter as stored text, for marking the tile
    // whose recipe is exactly the current look.
    final currentJson = jsonEncode(look.toJson());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Air between the preset grid and this section.
        const SizedBox(height: 14),
        // The section's title row.
        const Text(
          'My Looks',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        // What the shelf is, in one plain line.
        const Text(
          'Looks you saved yourself. Tap one to use it — the '
          'sliders stay yours to change afterwards.',
          style: TextStyle(fontSize: 12),
        ),
        const SizedBox(height: 8),
        // Save this look: stores the grade exactly as it stands.
        // Disabled while the grade is neutral (nothing to save).
        OutlinedButton.icon(
          key: const ValueKey<String>('save-this-look'),
          onPressed: canSave ? () => unawaited(_saveCurrentLook()) : null,
          icon: const Icon(Icons.bookmark_add_outlined, size: 18),
          label: const Text('Save this look'),
        ),
        // The hint that replaces the button's job when the grade
        // is neutral: say why it is off, never just grey it.
        if (!canSave)
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text(
              'Pick a filter or move a slider first — then this '
              'grade can be saved as a look.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        const SizedBox(height: 4),
        // The shelf's cap, printed where the shelf lives (the
        // store enforces exactly this number).
        const Text(
          'Up to ${LooksStore.maxLooks} looks are kept. When a '
          'new one is saved past that, the oldest is removed.',
          style: TextStyle(fontSize: 12),
        ),
        const SizedBox(height: 8),
        // Bring in a look: a look file someone sent (the tile
        // share buttons write them) lands on this same shelf.
        OutlinedButton.icon(
          key: const ValueKey<String>('bring-in-a-look'),
          onPressed: () => unawaited(_bringInLook()),
          icon: const Icon(Icons.file_download_outlined, size: 18),
          label: const Text('Bring in a look'),
        ),
        // The shelf itself: the preset grid's shape and spacing,
        // one live-preview tile per saved look, newest first.
        if (_myLooks.isNotEmpty) ...[
          const SizedBox(height: 8),
          GridView.count(
            key: const ValueKey<String>('my-looks-grid'),
            crossAxisCount: 3,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (var i = 0; i < _myLooks.length; i++)
                _MyLookTile(
                  key: ValueKey<String>('my-look-$i'),
                  look: _myLooks[i],
                  clip: clip,
                  previews: _filterPreviews,
                  // The panel's fix wiring, on to the tile.
                  chainPrefix: fixChain,
                  previewTag: fixTag,
                  selected: jsonEncode(_myLooks[i].filter.toJson()) ==
                      currentJson,
                  accent: accent,
                  onTap: () => _applySavedLook(_myLooks[i]),
                  onDelete: () =>
                      unawaited(_deleteSavedLook(_myLooks[i])),
                  onShare: () =>
                      unawaited(_shareSavedLook(_myLooks[i])),
                ),
            ],
          ),
        ],
        // The outcome line: an applied look whose LUT file was
        // gone is named here, plainly (never a silent substitute)
        // — and so are the bring-in flow's results (wave 35).
        if (_lookMessage.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            _lookMessage,
            key: const ValueKey<String>('my-look-message'),
            style: const TextStyle(fontSize: 12),
          ),
        ],
      ],
    );
  }

  // The Filters panel's "My Setups" section (wave 51): the
  // user's own saved look-and-sound setups — a save button
  // over a list of rows, directly under My Looks. A setup is
  // a BUNDLE, not a picture, so the shelf is rows, not preview
  // tiles: each row names the setup, says in one line what is
  // inside it, and carries rename and delete; tapping the row
  // applies the whole bundle in one undo step. The cap is
  // printed under the button, with its rule (a full shelf
  // refuses a save — nothing is ever pushed out silently),
  // and an apply that could not carry everything (a named
  // LUT, a sticker photo) says so in the message line under
  // the rows (see _applySavedSetup).
  Widget _buildMySetupsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Air between My Looks and this section.
        const SizedBox(height: 14),
        // The section's title row.
        const Text(
          'My Setups',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        // What the shelf is, in one plain line — including the
        // promise that applying restyles, never replaces, the
        // project's own content.
        const Text(
          'Your whole look and sound, saved under a name. Tap '
          'one to set this project up the same way — your '
          'clips, title words and caption lines stay yours.',
          style: TextStyle(fontSize: 12),
        ),
        const SizedBox(height: 8),
        // Save this setup: captures the held slots exactly as
        // they stand. Always live — even a plain setup is a
        // setup worth recalling — and a full shelf explains
        // itself in the message line instead of opening the
        // name dialog (see _saveCurrentSetup).
        OutlinedButton.icon(
          key: const ValueKey<String>('save-this-setup'),
          onPressed: () => unawaited(_saveCurrentSetup()),
          icon: const Icon(Icons.bookmark_add_outlined, size: 18),
          label: const Text('Save current as a setup'),
        ),
        const SizedBox(height: 4),
        // The shelf's cap, printed where the shelf lives (the
        // store enforces exactly this number, with no silent
        // eviction — the setups store's cap rule).
        const Text(
          'Up to ${SetupsStore.maxSetups} setups are kept. '
          'When the shelf is full, delete one to save another.',
          style: TextStyle(fontSize: 12),
        ),
        // The shelf itself: one row per saved setup, newest
        // first.
        if (_mySetups.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (var i = 0; i < _mySetups.length; i++)
            _SetupRow(
              key: ValueKey<String>('my-setup-$i'),
              setup: _mySetups[i],
              index: i,
              onTap: () => _applySavedSetup(_mySetups[i]),
              onRename: () =>
                  unawaited(_renameSavedSetup(_mySetups[i])),
              onDelete: () =>
                  unawaited(_deleteSavedSetup(_mySetups[i])),
            ),
        ],
        // The outcome line: a full-shelf refusal, or an
        // applied setup's named gap (never a silent drop).
        if (_setupMessage.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            _setupMessage,
            key: const ValueKey<String>('my-setup-message'),
            style: const TextStyle(fontSize: 12),
          ),
        ],
      ],
    );
  }

  // One filter adjustment row: the name, the slider, and the live
  // value. Shared by all thirteen slider rows (Intensity, Character,
  // Brightness, Contrast, Saturation, Highlights, Shadows,
  // Sharpen, Warmth, Tint, Black point, Midtones, White point) so
  // they can never drift apart in shape. [format] renders
  // the live value (two decimals
  // when not given). Drag start/end maintain the _filterDragging
  // flag that protects the values from _syncWithState.
  Widget _filterSlider({
    required String label,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
    required ValueChanged<double> onChangeEnd,
    String Function(double)? format,
  }) {
    return Row(
      children: [
        // The adjustment's name, fixed width so the sliders line up.
        SizedBox(width: 92, child: Text(label)),
        // The slider itself, taking the middle of the row.
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChangeStart: (_) => _filterDragging = true,
            onChanged: onChanged,
            onChangeEnd: (v) {
              // The drag is over BEFORE the value lands in the state,
              // so the sync that follows may mirror it back safely.
              _filterDragging = false;
              onChangeEnd(v);
            },
          ),
        ),
        // The live value, formatted, fixed width.
        SizedBox(
          width: 44,
          child: Text(
            format?.call(value) ?? value.toStringAsFixed(2),
            textAlign: TextAlign.right,
          ),
        ),
      ],
    );
  }

  // One library card for the Effects and Transition grids: a big
  // icon over the choice's name, in a rounded box whose border and
  // fill take the accent while the choice is the applied one — the
  // same selection language as the Filters tiles and the tool line,
  // so the whole library reads as one family.
  Widget _libraryCard({
    required IconData icon,
    required String label,
    required bool isSelected,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        decoration: BoxDecoration(
          color: isSelected
              ? accent.withValues(alpha: 0.25)
              : Colors.white10,
          border: Border.all(
            color: isSelected ? accent : Colors.white24,
            width: isSelected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // The choice's pictogram.
            Icon(icon, size: 26, color: Colors.white),
            const SizedBox(height: 4),
            // The choice's name, one line, centred.
            Text(
              label,
              style: const TextStyle(fontSize: 12, color: Colors.white),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  // The Effects panel: the SELECTED clip's one visual effect, as a
  // grid of name cards (icon + name) in the Filters library's
  // 3-column shape — no live previews here (the filters are the
  // preview showcase), just big clear cards. The applied effect's
  // card carries the accent outline, like every library choice.
  // Under the grid, a doseable effect (Vignette, Soft Blur, Extra
  // Sharp, Slow Zoom) offers its Amount slider; the two binary
  // effects (Mirror, Negative) print instead that they have no
  // strength to set. Capped scroll like the other tall panels.
  Widget _buildEffectsPanel() {
    // The clip the effect applies to.
    final selected = _state.selectedClip;
    // No selection: say so instead of showing dead cards.
    if (selected == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _panelHeader('Effects'),
          const Text('Select a clip on the timeline first.'),
        ],
      );
    }
    // The theme accent, used to mark the applied effect's card.
    final accent = Theme.of(context).colorScheme.primary;
    // The most height the panel content may take (the same maths
    // as the Filters panel).
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;

    // One pictogram per effect, in enum order.
    const icons = {
      ClipEffect.none: Icons.block,
      ClipEffect.vignette: Icons.vignette,
      ClipEffect.mirror: Icons.flip,
      ClipEffect.negative: Icons.invert_colors,
      ClipEffect.softBlur: Icons.blur_on,
      ClipEffect.extraSharp: Icons.details,
      ClipEffect.slowZoom: Icons.zoom_in,
    };

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('effects-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Effects'),
            // Which clip this effect belongs to.
            Text(
              'Selected: ${selected.fileName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),
            // The effect cards: one per effect, 3 to a row.
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate:
                  const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                childAspectRatio: 1.3,
              ),
              itemCount: ClipEffect.values.length,
              itemBuilder: (context, index) {
                // The effect this card stands for.
                final effect = ClipEffect.values[index];
                return _libraryCard(
                  icon: icons[effect]!,
                  label: effect.label,
                  isSelected: effect == selected.effect,
                  accent: accent,
                  onTap: () => _state.setEffect(selected.id, effect),
                );
              },
            ),
            // Amount: how strongly the chosen effect applies.
            // Only the doseable effects have a strength to set;
            // the slider moves the local value freely and lands
            // in the state when the finger lifts (one undo step
            // per drag — the trim sliders' habit).
            if (selected.effect.isDoseable) ...[
              const SizedBox(height: 8),
              Text('Amount: ${_fxAmount.round()}%'),
              Slider(
                // A key so tests can address the slider.
                key: const ValueKey<String>('effect-amount'),
                value: _fxAmount.clamp(0, 100),
                min: 0,
                max: 100,
                divisions: 100,
                onChanged: (v) => setState(() {
                  _fxDragging = true;
                  _fxAmount = v;
                }),
                onChangeEnd: (v) {
                  _state.setEffectAmount(selected.id, v.round());
                  _fxDragging = false;
                },
              ),
              // What the ends of the slider mean, in one line.
              const Text(
                '0% is no effect at all. 100% is the full effect.',
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
            ],
            // The binary effects have no strength: say so where
            // the slider would have stood, so the missing slider
            // never reads as a missing feature.
            if (selected.effect == ClipEffect.mirror ||
                selected.effect == ClipEffect.negative)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'This effect is on or off — it has no strength.',
                ),
              ),
          ],
        ),
      ),
    );
  }

  // The Speed panel: the four speed choices for the SELECTED clip, in
  // the same segmented style as the Size and Quality panels. One tap
  // applies; the clip's used duration everywhere follows at once
  // because it is derived from the speed (Clip.effectiveDuration).
  Widget _buildSpeedPanel() {
    // The clip the speed applies to.
    final selected = _state.selectedClip;
    // No selection: say so instead of showing dead choices.
    if (selected == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _panelHeader('Speed'),
          const Text('Select a clip on the timeline first.'),
        ],
      );
    }
    // The most height the panel content may take (the same maths
    // as the Filters panel). With the Curves row added, the panel
    // outgrows a short screen's share of the page, so it gets the
    // capped internal scroll like its siblings (the B2 lesson).
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('speed-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Speed'),
            // Which clip this speed belongs to, and what it does
            // to the clip's length — beginners should see the
            // effect in words.
            Text(
              'Selected: ${selected.fileName} — '
              'plays in ${formatDuration(selected.effectiveDuration)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),
            // The four speeds, labelled the way every editor
            // labels them. While a speed CURVE is chosen the row
            // greys out and stops answering taps — the curve has
            // replaced the one plain speed — and picking a speed
            // again (after clearing the curve with its None chip)
            // is what brings it back.
            Opacity(
              opacity: selected.speedCurve == SpeedCurve.none ? 1 : 0.4,
              child: IgnorePointer(
                ignoring: selected.speedCurve != SpeedCurve.none,
                child: SegmentedButton<double>(
                  segments: const [
                    ButtonSegment(value: 0.5, label: Text('0.5x')),
                    ButtonSegment(value: 1.0, label: Text('1x')),
                    ButtonSegment(value: 1.5, label: Text('1.5x')),
                    ButtonSegment(value: 2.0, label: Text('2x')),
                  ],
                  selected: {selected.speed},
                  onSelectionChanged: (s) =>
                      _state.setSpeed(selected.id, s.first),
                ),
              ),
            ),
            const SizedBox(height: 10),
            // Curves: the named speed curves — the clip plays at
            // changing speeds instead of one plain speed (VN's
            // preset curves). One chip per curve plus None, which
            // hands the clip back to its plain speed above.
            const Text(
              'Curves',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            // A key so tests can address the curve row directly.
            Wrap(
              key: const ValueKey<String>('speed-curves'),
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final curve in SpeedCurve.values)
                  ChoiceChip(
                    label: Text(curve.label),
                    selected: selected.speedCurve == curve,
                    onSelected: (_) =>
                        _state.setSpeedCurve(selected.id, curve),
                  ),
              ],
            ),
            // What a curve does, in plain words — only while one
            // is chosen, so the panel stays quiet in the plain
            // case.
            if (selected.speedCurve != SpeedCurve.none) ...[
              const SizedBox(height: 6),
              const Text(
                'The curve changes the speed as the clip plays. '
                'Pick None to go back to one plain speed.',
              ),
            ],
            // Play backwards and a curve cannot be on together
            // (see Clip.reversed): while the clip plays
            // backwards, choosing a curve above retires it —
            // said here, before the tap, in plain words.
            if (selected.reversed) ...[
              const SizedBox(height: 6),
              const Text(
                'This clip plays backwards. Choosing a curve '
                'turns Play backwards off — the two cannot be '
                'on together.',
              ),
            ],
          ],
        ),
      ),
    );
  }

  // The Transition panel: the project's one transition kind, applied
  // at EVERY join between clips, as a grid of visual cards (a
  // pictogram + the kind's name) in the library's shared card shape
  // — the old text chip row was part of the "dead panels" verdict.
  // Plus one plain line saying where the choice applies, so nobody
  // wonders whether it is per-clip. Fourteen cards make this a tall
  // panel, so it gets the capped scroll like the others.
  Widget _buildTransitionPanel() {
    // The kind currently stored on the project.
    final current = _state.project.transition;
    // The theme accent, used to mark the chosen card.
    final accent = Theme.of(context).colorScheme.primary;
    // The most height the panel content may take (the same maths
    // as the Filters panel).
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;

    // One pictogram per kind, in enum order: arrows for the wipes
    // and slides (direction = the way the new clip travels), a ring
    // and a disc for the circles, a grid for the pixel break-up.
    const icons = {
      TransitionKind.none: Icons.block,
      TransitionKind.dissolve: Icons.gradient,
      TransitionKind.fadeBlack: Icons.dark_mode,
      TransitionKind.slideLeft: Icons.arrow_back,
      TransitionKind.wipeLeft: Icons.keyboard_arrow_left,
      TransitionKind.wipeRight: Icons.keyboard_arrow_right,
      TransitionKind.slideRight: Icons.arrow_forward,
      TransitionKind.circleOpen: Icons.radio_button_unchecked,
      TransitionKind.fadeWhite: Icons.light_mode,
      TransitionKind.pixelize: Icons.grid_view,
      TransitionKind.circleClose: Icons.circle,
      TransitionKind.wipeUp: Icons.keyboard_arrow_up,
      TransitionKind.slideDown: Icons.arrow_downward,
      TransitionKind.zoomIn: Icons.zoom_in,
    };

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('transition-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Transition'),
            // The kind cards: one per transition, 3 to a row. A
            // key on the wrapper so tests can address the library.
            SizedBox(
              key: const ValueKey<String>('transition-choices'),
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate:
                    const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  childAspectRatio: 1.3,
                ),
                itemCount: TransitionKind.values.length,
                itemBuilder: (context, index) {
                  // The kind this card stands for.
                  final kind = TransitionKind.values[index];
                  return _libraryCard(
                    icon: icons[kind]!,
                    label: kind.label,
                    isSelected: kind == current,
                    accent: accent,
                    onTap: () => _state.setTransition(kind),
                  );
                },
              ),
            ),
            const SizedBox(height: 4),
            // Where the choice applies, in plain words.
            const Text('Applies between all clips'),
          ],
        ),
      ),
    );
  }

  // The Text panel: the project's one title. A text field for the
  // words (typing writes straight into the state, so what is typed is
  // what exports), then the position / size / colour / style / timing
  // choices as segmented buttons in the Size panel's style, and a
  // Clear button that empties the title (empty text = no title).
  //
  // This is the tallest panel, so its content sits in a height-capped
  // scroll view: on ordinary phones everything is visible at once,
  // and on a short screen the panel's own lower rows scroll a little
  // instead of overflowing the fixed editor column (the page itself,
  // the timeline and the tool line never move — sal's rule).
  Widget _buildTextPanel() {
    // The title currently stored on the project (the choices read it
    // directly; the field reads its controller — see the field note).
    final title = _state.project.title;
    // The most height the panel content may take: the screen minus
    // the fixed chrome around it — app bar 56, timeline 84, the
    // status line (up to 56; it grows with the system font size),
    // tool line 84, and the panel's own margin and padding 32,
    // totalling 312, as measured by the small-screen tests — with a
    // floor so it never vanishes. Every capped panel uses this same
    // maths (Text, Audio, Filters, Export).
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('text-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Text'),
            // Styles: the whole-recipe tiles — one tap sets the
            // style, colour, size, spacing, capitals and arrival
            // together (the words, position, timing and bend are
            // NOT part of a recipe and stay as they are). A tile
            // is an action, not a state: afterwards every control
            // below still changes its own field on its own.
            const Text(
              'Styles',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            _TitleStylePresetTiles(
              renderer: _titleRenderer,
              onSelected: (preset) => _state.setTitle(
                preset.applyTo(_state.project.title),
              ),
            ),
            const SizedBox(height: 10),
            // Effects: the whole-image transformations laid over
            // the drawn title (see TitleEffect) — one tile per
            // effect, each showing the word "Title" rendered by
            // the title PNG renderer with that effect on. Unlike
            // a Style recipe, an effect IS a state — one field
            // of the title — so the chosen tile stays marked,
            // and tapping a tile is one undo step.
            const Text(
              'Effects',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            _TitleEffectTiles(
              renderer: _titleRenderer,
              selected: title.effect,
              // A bent title draws no effect (the arc is painted
              // letter by letter; effects are whole-image), so
              // the tiles sleep while a bend is on — and the
              // line under them says why, in print.
              enabled: title.bend == 0,
              onSelected: (effect) => _state.setTitle(
                _state.project.title.copyWith(effect: effect),
              ),
            ),
            // The bend limit, said out loud where the two
            // choices meet. The stored effect is NOT cleared —
            // it draws again when the title straightens.
            if (title.bend != 0)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  'Effects work on straight titles — set Bend '
                  'to Flat to use them.',
                  style: TextStyle(fontSize: 12, color: Colors.white60),
                ),
              ),
            const SizedBox(height: 10),
            // The words themselves. Every change lands in the state
            // at once, so the panel and the project can never
            // disagree. Dense, to keep this tall panel compact.
            TextField(
              controller: _titleController,
              decoration: const InputDecoration(
                hintText: 'Title text',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (value) => _state.setTitle(
                _state.project.title.copyWith(text: value),
              ),
            ),
            const SizedBox(height: 6),
            // Position: where the title sits on the frame.
            SegmentedButton<TitlePosition>(
              segments: const [
                ButtonSegment(value: TitlePosition.top, label: Text('Top')),
                ButtonSegment(
                    value: TitlePosition.center, label: Text('Center')),
                ButtonSegment(
                    value: TitlePosition.bottom, label: Text('Bottom')),
              ],
              selected: {title.position},
              onSelectionChanged: (s) => _state.setTitle(
                _state.project.title.copyWith(position: s.first),
              ),
            ),
            const SizedBox(height: 6),
            // Size: how big the title text is drawn.
            SegmentedButton<TitleSize>(
              segments: const [
                ButtonSegment(value: TitleSize.small, label: Text('Small')),
                ButtonSegment(
                    value: TitleSize.medium, label: Text('Medium')),
                ButtonSegment(value: TitleSize.large, label: Text('Large')),
              ],
              selected: {title.size},
              onSelectionChanged: (s) => _state.setTitle(
                _state.project.title.copyWith(size: s.first),
              ),
            ),
            const SizedBox(height: 6),
            // My Brand colours, FIRST in the colour row (the kit
            // surfaces where it is used): one chip per saved
            // colour, its name under it; a tap paints the title
            // with that colour — the custom colour on the title
            // settings, over the built-in choice underneath
            // (picking a built-in below clears it again).
            if (_brandKit.colours.isNotEmpty) ...[
              BrandColourChips(
                colours: _brandKit.colours,
                selectedArgb: title.customArgb,
                onPick: (brand) => _state.setTitle(
                  _state.project.title.copyWith(customArgb: brand.argb),
                ),
              ),
              const SizedBox(height: 6),
            ],
            // Colour: the title's colour, labelled by name.
            SegmentedButton<TitleColor>(
              segments: const [
                ButtonSegment(value: TitleColor.white, label: Text('White')),
                ButtonSegment(
                    value: TitleColor.yellow, label: Text('Yellow')),
                ButtonSegment(value: TitleColor.red, label: Text('Red')),
                ButtonSegment(
                    value: TitleColor.cyan, label: Text('Light Blue')),
              ],
              selected: {title.color},
              onSelectionChanged: (s) => _state.setTitle(
                // A built-in pick clears any brand colour: the
                // row the user just tapped is the colour the
                // title gets.
                _state.project.title.copyWith(
                  color: s.first,
                  clearCustomArgb: true,
                ),
              ),
            ),
            // "Save this colour to My Brand" — the kit grows
            // from the work: while the title wears a BUILT-IN
            // colour, this small action saves that colour into
            // the kit (a name dialog, prefilled with the
            // colour's name). Once a brand colour is on the
            // title the action steps aside — that colour is in
            // the kit by definition.
            if (title.customArgb == null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  // A key so tests can address the action.
                  key: const ValueKey<String>('save-colour-to-brand'),
                  onPressed: () => saveColourToBrand(
                    context: context,
                    store: _brandStore,
                    colourName: title.color.label,
                    argb: title.color.argb,
                    onSaved: () => unawaited(_loadBrandKit()),
                  ),
                  icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                  label: const Text('Save this colour to My Brand'),
                ),
              ),
            const SizedBox(height: 6),
            // Style: how the letters are drawn — LIVE preview
            // chips, one per style, each showing a small sample of
            // the title (the word "Title" while the field is
            // empty) rendered by the title PNG renderer in that
            // style and the currently chosen colour, so the user
            // picks by seeing. Tapping a chip stores the style.
            _TitleStylePreviews(
              renderer: _titleRenderer,
              sampleText:
                  title.text.trim().isEmpty ? 'Title' : title.text,
              color: title.color,
              customArgb: title.customArgb,
              letterSpacing: title.letterSpacing,
              allCaps: title.allCaps,
              selected: title.style,
              onSelected: (style) => _state.setTitle(
                _state.project.title.copyWith(style: style),
              ),
            ),
            const SizedBox(height: 8),
            // Letter spacing: extra air between the letters (or a
            // slight tightening below zero) — written straight
            // into the state like the words themselves, so what
            // the slider shows is what exports.
            Row(
              children: [
                // The control's name, the filters rows' width so
                // the panel's sliders line up.
                const SizedBox(width: 92, child: Text('Spacing')),
                // The slider itself, taking the middle of the row.
                Expanded(
                  child: Slider(
                    // A key so tests can address the slider.
                    key: const ValueKey<String>('title-letter-spacing'),
                    value: title.letterSpacing,
                    min: TitleSettings.letterSpacingMin,
                    max: TitleSettings.letterSpacingMax,
                    divisions: 22,
                    onChanged: (v) => _state.setTitle(
                      _state.project.title.copyWith(letterSpacing: v),
                    ),
                  ),
                ),
                // The live value, signed, fixed width.
                SizedBox(
                  width: 44,
                  child: Text(
                    title.letterSpacing == 0
                        ? '0'
                        : '${title.letterSpacing > 0 ? '+' : ''}'
                            '${title.letterSpacing.round()}',
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ),
            // ALL CAPS: the title drawn in capitals. A render
            // choice only — the hint says so, because the words in
            // the field above keep their typed case.
            Row(
              children: [
                const Expanded(child: Text('ALL CAPS')),
                Switch(
                  // A key so tests can address the switch.
                  key: const ValueKey<String>('title-all-caps'),
                  value: title.allCaps,
                  onChanged: (v) => _state.setTitle(
                    _state.project.title.copyWith(allCaps: v),
                  ),
                ),
              ],
            ),
            const Text(
              'Capitals in the video — the words you typed stay '
              'as they are.',
              style: TextStyle(fontSize: 12, color: Colors.white60),
            ),
            const SizedBox(height: 8),
            // Bend: the title's line of letters curves — up like
            // a rainbow or down like a smile — written straight
            // into the state like the spacing, so what the slider
            // shows is what exports.
            Row(
              children: [
                // The control's name, the panel's slider width.
                const SizedBox(width: 92, child: Text('Bend')),
                // The slider itself, taking the middle of the row.
                Expanded(
                  child: Slider(
                    // A key so tests can address the slider.
                    key: const ValueKey<String>('title-bend'),
                    value: title.bend.toDouble(),
                    min: TitleSettings.bendMin.toDouble(),
                    max: TitleSettings.bendMax.toDouble(),
                    divisions: 40,
                    onChanged: (v) => _state.setTitle(
                      _state.project.title.copyWith(bend: v.round()),
                    ),
                  ),
                ),
                // The live value, signed, fixed width.
                SizedBox(
                  width: 44,
                  child: Text(
                    title.bend == 0
                        ? '0'
                        : '${title.bend > 0 ? '+' : ''}${title.bend}',
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ),
            // The slider's ends in plain words: which way the
            // curve goes at each end, and flat in the middle.
            const Row(
              children: [
                // The negative end: the smile.
                Expanded(
                  child: Text(
                    'Curves down',
                    style: TextStyle(fontSize: 11, color: Colors.white60),
                  ),
                ),
                // The middle: no curve at all.
                Expanded(
                  child: Text(
                    'Flat',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, color: Colors.white60),
                  ),
                ),
                // The positive end: the rainbow.
                Expanded(
                  child: Text(
                    'Curves up',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 11, color: Colors.white60),
                  ),
                ),
              ],
            ),
            // The one bend limit, said out loud: a bent title
            // cannot type letter by letter (the export draws it
            // whole), so the panel says so where the two choices
            // meet instead of letting the export quietly differ.
            if (title.animation == TitleAnimation.typewriter &&
                title.bend != 0)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  'Typewriter types letter by letter only on '
                  'straight titles.',
                  style: TextStyle(fontSize: 12, color: Colors.white60),
                ),
              ),
            // The effect clause of the typewriter note: the
            // growing prefixes draw without the title's effect
            // (an effect transforms the WHOLE title), so the
            // effect lands with the finished word — said here,
            // where the two choices meet, rather than letting
            // the export quietly differ. (While bent there is
            // no typing at all, so the bend note above carries
            // that case alone.)
            if (title.animation == TitleAnimation.typewriter &&
                title.bend == 0 &&
                title.effect != TitleEffect.none)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  'Typewriter types letter by letter — and any '
                  'title effect appears with the finished word.',
                  style: TextStyle(fontSize: 12, color: Colors.white60),
                ),
              ),
            const SizedBox(height: 8),
            // Animation: how the title ARRIVES — preview chips in
            // the style chips' grammar (a sample over the name).
            // The Typewriter chip samples the title half-typed, so
            // the choice reads at a glance; the samples are stills,
            // the motion itself is in the export.
            const Text(
              'Animation',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            _TitleAnimationPreviews(
              renderer: _titleRenderer,
              sampleText:
                  title.text.trim().isEmpty ? 'Title' : title.text,
              color: title.color,
              customArgb: title.customArgb,
              style: title.style,
              letterSpacing: title.letterSpacing,
              allCaps: title.allCaps,
              selected: title.animation,
              onSelected: (animation) => _state.setTitle(
                _state.project.title.copyWith(animation: animation),
              ),
            ),
            const SizedBox(height: 10),
            // Movement: the title's keyframe track, offered as
            // named Moves (the VN/CapCut surface over the real
            // track — models/motion_track.dart). One tap writes
            // the whole track: the model authors it against the
            // title's position and its timing window AS THEY STAND
            // NOW, so changing the position or timing afterwards
            // does not re-author the move — pick the move again
            // and it does. Still clears the track. A move is an
            // action, not a state (the Styles tiles' rule): no
            // chip stays lit, the track simply sits on the title
            // until another move replaces it.
            const Text(
              'Movement',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Wrap(
              // A key so tests can address the move row directly.
              key: const ValueKey<String>('title-moves'),
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final move in TitleMove.values)
                  OutlinedButton(
                    // A key so tests can address one move directly.
                    key: ValueKey<String>('title-move-${move.name}'),
                    onPressed: () {
                      // The move's track, authored against the
                      // title's position and window as they stand
                      // (null for Still — the clearing move).
                      final track = titleMoveTrack(
                        move,
                        position: title.position,
                        windowSeconds: titleWindowSeconds(
                          title.timing,
                          _state.project.totalDuration.inMilliseconds /
                              1000,
                        ),
                      );
                      // One setTitle = one undo step, whichever
                      // way the tap goes.
                      _state.setTitle(
                        track == null
                            ? title.copyWith(clearMotion: true)
                            : title.copyWith(motion: track),
                      );
                    },
                    child: Text(move.label),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            // The scope note, said where the choice is made:
            // while a movement is on, the Animation above does
            // nothing — the track is the title's arrival and
            // movement, whole.
            const Text(
              "A movement replaces the title's animation while "
              'it is on.',
              style: TextStyle(fontSize: 12, color: Colors.white60),
            ),
            const SizedBox(height: 6),
            // Make my own: the key editor for a hand-built
            // track (wave 37). It seeds a custom track from the
            // title's position as it stands now, then lists the
            // keys for editing — each change lands through
            // setTitle, one undo step at a time. Picking a
            // named Move above replaces the track (and folds
            // this section back to its seed button).
            _CustomMoveSection(
              // A key so tests can address the section itself.
              key: const ValueKey<String>('title-custom-move-section'),
              prefix: 'title',
              motion: title.motion,
              position: title.position,
              windowSeconds: titleWindowSeconds(
                title.timing,
                _state.project.totalDuration.inMilliseconds / 1000,
              ),
              onApply: (track) => _state.setTitle(
                title.copyWith(motion: track),
              ),
            ),
            const SizedBox(height: 6),
            // Timing: how long the title stays on screen.
            SegmentedButton<TitleTiming>(
              segments: const [
                ButtonSegment(
                    value: TitleTiming.wholeVideo,
                    label: Text('Whole video')),
                ButtonSegment(
                    value: TitleTiming.first3s, label: Text('First 3s')),
                ButtonSegment(
                    value: TitleTiming.first5s, label: Text('First 5s')),
              ],
              selected: {title.timing},
              onSelectionChanged: (s) => _state.setTitle(
                _state.project.title.copyWith(timing: s.first),
              ),
            ),
            // Clear: empty words and default choices — no title at
            // all. Greyed out when the title is already the default.
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: title.text.isEmpty &&
                        title.position == TitlePosition.top &&
                        title.size == TitleSize.medium &&
                        title.color == TitleColor.white &&
                        title.customArgb == null &&
                        title.style == TitleStyle.plain &&
                        title.effect == TitleEffect.none &&
                        title.timing == TitleTiming.wholeVideo &&
                        title.animation == TitleAnimation.none &&
                        title.letterSpacing == 0 &&
                        !title.allCaps &&
                        title.bend == 0 &&
                        title.motion == null
                    ? null
                    : () {
                        // Empty the field as well as the state.
                        _titleController.clear();
                        _state.setTitle(const TitleSettings());
                      },
                child: const Text('Clear'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // The Captions panel: the project's manual captions — the
  // hand-typed lines, each with the stretch of the video it
  // covers (models/captions.dart). The switch turns the set on;
  // each line is a row (its words, its window as m:ss – m:ss)
  // that opens the line editor on tap, with a delete button of
  // its own; "Add line" starts a new line where the last one
  // ended. Under the list, the ONE style every line shares, in
  // the Text panel's segmented style. A panel that can grow
  // tall (many lines), so it gets the capped scroll like the
  // others.
  Widget _buildCaptionsPanel() {
    // The captions currently stored on the project.
    final captions = _state.project.captions;
    // The project's length in seconds — the bound every line's
    // window is edited against.
    final totalSec =
        _state.project.totalDuration.inMilliseconds / 1000;
    // The most height the panel content may take (the tall
    // panels' shared maths — see _buildTextPanel).
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('captions-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Captions'),
            // What these are, in plain words — printed exactly
            // as the feature promises it.
            const Text(
              'Type what is said, and when. Captions are drawn '
              'into the video.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 8),
            // Auto captions (wave 68): the phone listens to
            // the selected clip itself and writes the lines.
            // The button stands ABOVE the switch — it is the
            // way in for a user who has no captions yet, and a
            // successful listen turns the set on itself.
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                // A key so tests can address the button.
                key: const ValueKey<String>('captions-auto'),
                onPressed: _openAutoCaptions,
                icon: const Icon(Icons.subtitles),
                label: const Text('Auto captions'),
              ),
            ),
            const SizedBox(height: 8),
            // The on/off switch: off, the lines and the style
            // sleep below and the export carries no captions.
            Row(
              children: [
                // The switch's name.
                const Expanded(child: Text('Captions')),
                Switch(
                  // A key so tests can address the switch.
                  key: const ValueKey<String>('captions-enabled'),
                  value: captions.enabled,
                  onChanged: (on) => _state.setCaptions(
                    _state.project.captions.copyWith(enabled: on),
                  ),
                ),
              ],
            ),
            // The lines and the style exist only while the set
            // is on (the overlay panel's chroma habit).
            if (captions.enabled) ...[
              const SizedBox(height: 4),
              // One row per line, in the stored (sorted) order.
              for (var i = 0; i < captions.lines.length; i++)
                _captionLineRow(i, captions.lines[i]),
              // The way in: a new line starting where the last
              // one ended (or at 0), two seconds long, its words
              // empty — the editor opens on it at once, its text
              // field focused (see _addCaptionLine).
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  // A key so tests can address the button.
                  key: const ValueKey<String>('captions-add-line'),
                  onPressed: _addCaptionLine,
                  icon: const Icon(Icons.add),
                  label: const Text('Add line'),
                ),
              ),
              const SizedBox(height: 10),
              // Style (wave 68): which LOOK draws the lines —
              // the captions' own (Standard: the size,
              // background and colour below) or the GTA6
              // Clipper look, which owns its appearance.
              const Text(
                'Style',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              SegmentedButton<CaptionLook>(
                // A key so tests can address this control.
                key: const ValueKey<String>('captions-look'),
                segments: [
                  for (final look in CaptionLook.values)
                    ButtonSegment(
                      value: look,
                      label: Text(look.label),
                    ),
                ],
                selected: {captions.style.look},
                onSelectionChanged: (s) => _state.setCaptions(
                  _state.project.captions.copyWith(
                    style: _state.project.captions.style
                        .copyWith(look: s.first),
                  ),
                ),
              ),
              // Under the Clipper look, what it is, in plain
              // words — and the background and colour rows
              // below sleep, because the look owns them (the
              // title Clipper style's own habit).
              if (captions.style.look == CaptionLook.clipper) ...[
                const SizedBox(height: 6),
                const Text(
                  'Clipper style: white capitals with a black '
                  'outline. The word being spoken turns yellow.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
              const SizedBox(height: 10),
              // Size: how big every line is drawn — the Text
              // panel's size choice, in its segmented style.
              const Text(
                'Size',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              SegmentedButton<CaptionSize>(
                // A key so tests can address this control.
                key: const ValueKey<String>('captions-size'),
                segments: [
                  for (final size in CaptionSize.values)
                    ButtonSegment(
                      value: size,
                      label: Text(size.label),
                    ),
                ],
                selected: {captions.style.size},
                onSelectionChanged: (s) => _state.setCaptions(
                  _state.project.captions.copyWith(
                    style: _state.project.captions.style
                        .copyWith(size: s.first),
                  ),
                ),
              ),
              // Background and Colour belong to the Standard
              // look alone: under Clipper they sleep (the look
              // owns its white and its outline — see the note
              // above), so the two sections stand only while
              // the standard look is chosen.
              if (captions.style.look == CaptionLook.standard) ...[
              const SizedBox(height: 10),
              // Background: what sits behind the letters — the
              // dark bar, or nothing.
              const Text(
                'Background',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              SegmentedButton<CaptionBackground>(
                // A key so tests can address this control.
                key: const ValueKey<String>('captions-background'),
                segments: [
                  for (final background in CaptionBackground.values)
                    ButtonSegment(
                      value: background,
                      label: Text(background.label),
                    ),
                ],
                selected: {captions.style.background},
                onSelectionChanged: (s) => _state.setCaptions(
                  _state.project.captions.copyWith(
                    style: _state.project.captions.style
                        .copyWith(background: s.first),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              // Colour: the letters' colour — the title's colour
              // set, in the Text panel's segmented style.
              const Text(
                'Colour',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              SegmentedButton<TitleColor>(
                // A key so tests can address this control.
                key: const ValueKey<String>('captions-colour'),
                segments: const [
                  ButtonSegment(
                      value: TitleColor.white, label: Text('White')),
                  ButtonSegment(
                      value: TitleColor.yellow, label: Text('Yellow')),
                  ButtonSegment(
                      value: TitleColor.red, label: Text('Red')),
                  ButtonSegment(
                      value: TitleColor.cyan, label: Text('Light Blue')),
                ],
                selected: {captions.style.color},
                onSelectionChanged: (s) => _state.setCaptions(
                  _state.project.captions.copyWith(
                    style: _state.project.captions.style
                        .copyWith(color: s.first),
                  ),
                ),
              ),
              ],
              // The length the windows are edited against, in
              // print, when there is a video to measure.
              if (totalSec > 0) ...[
                const SizedBox(height: 8),
                Text(
                  'Video length: '
                  '${formatClock(Duration(milliseconds: (totalSec * 1000).round()))}',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  // One caption line's row in the Captions panel: its words (or
  // "Empty line" while it has none), its window as m:ss – m:ss
  // under them, a delete button, and the whole row tappable into
  // the line editor. [index] is the line's place in the stored
  // (sorted) list — the same index the editor and the delete
  // act on.
  Widget _captionLineRow(int index, CaptionLine line) {
    // The window as clock text, start and end.
    String clock(double seconds) => formatClock(
          Duration(milliseconds: (seconds * 1000).round()),
        );
    return InkWell(
      // A key so tests can address this row directly.
      key: ValueKey<String>('caption-row-$index'),
      // The tap opens the line editor for this line.
      onTap: () => _editCaptionLine(index),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            // The words and the window, stacked.
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // The line's words — or the plain note that
                  // it has none yet (a blank line draws nothing
                  // and writes no .srt block, but it can be
                  // typed into).
                  Text(
                    line.hasText ? line.text : 'Empty line',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  // The window, in the clock shape.
                  Text(
                    '${clock(line.startSeconds)} – '
                    '${clock(line.endSeconds)}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
            // Delete: this line only, one undo step.
            IconButton(
              // A key so tests can address this button.
              key: ValueKey<String>('caption-delete-$index'),
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Delete line',
              onPressed: () {
                // The lines without this one.
                final lines = [..._state.project.captions.lines]
                  ..removeAt(index);
                _state.setCaptions(
                  _state.project.captions.copyWith(lines: lines),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  // "Add line": appends a fresh line — starting where the last
  // line ended (or at 0 when there are none), two seconds long,
  // its words empty — then opens the line editor on it at once,
  // its text field focused, so the tap flows straight into
  // typing the words.
  Future<void> _addCaptionLine() async {
    // The stored lines (sorted — the last one's end is the
    // latest moment a line covers).
    final lines = _state.project.captions.lines;
    // Where the new line starts: the last line's end, or 0.
    final start = lines.isEmpty ? 0.0 : lines.last.endSeconds;
    // The fresh line: two seconds from there, no words yet.
    final fresh = CaptionLine(
      startSeconds: start,
      endSeconds: start + 2,
      text: '',
    );
    _state.setCaptions(
      _state.project.captions.copyWith(lines: [...lines, fresh]),
    );
    // The new line's index in the stored list: setCaptions
    // stores sorted, and the fresh line starts at or after
    // every stored line's start, so it sorts last.
    final index = _state.project.captions.lines.length - 1;
    // Straight into its editor.
    await _editCaptionLine(index);
  }

  // The line editor: a small dialog holding the line's words
  // and its start/end sliders, bounded by the project's length.
  // Saving replaces the line at [index] (one undo step);
  // cancelling leaves the stored line exactly as it was. The
  // dialog edits LOCAL state only — nothing reaches the project
  // until Save (the _SaveExportPresetDialog habit).
  Future<void> _editCaptionLine(int index) async {
    // The line as stored (the dialog's starting point).
    final lines = _state.project.captions.lines;
    if (index < 0 || index >= lines.length) return;
    final initial = lines[index];
    // The project's length: the sliders' outer bound.
    final totalSec =
        _state.project.totalDuration.inMilliseconds / 1000;
    // The edited line, or null when the dialog was cancelled.
    final edited = await showDialog<CaptionLine>(
      context: context,
      builder: (context) => _CaptionLineDialog(
        initial: initial,
        totalSeconds: totalSec,
      ),
    );
    // Cancelled (or the screen went away): nothing changes.
    if (edited == null || !mounted) return;
    // The line to store: the dialog's line, with the word
    // timings (wave 68) dealt with honestly — they describe
    // the words as HEARD, so an edit to the words retires
    // them (the line then draws whole, like any typed line),
    // while a moved window shifts them by the same amount,
    // so the highlight still lands on the same speech.
    var stored = edited;
    if (edited.text != initial.text) {
      // The words changed: the timings described other
      // words, and are dropped (words: null by construction).
      stored = CaptionLine(
        startSeconds: edited.startSeconds,
        endSeconds: edited.endSeconds,
        text: edited.text,
      );
    } else if (initial.words != null &&
        edited.startSeconds != initial.startSeconds) {
      // The window moved, the words did not: shift every
      // timing by the move, so they still describe the same
      // speech in its new place.
      final shift = edited.startSeconds - initial.startSeconds;
      stored = CaptionLine(
        startSeconds: edited.startSeconds,
        endSeconds: edited.endSeconds,
        text: edited.text,
        words: [
          for (final word in initial.words!)
            CaptionWord(
              text: word.text,
              startSeconds: word.startSeconds + shift,
              endSeconds: word.endSeconds + shift,
            ),
        ],
      );
    }
    // The stored lines with this one replaced. The state
    // re-sorts on the way in, so an edited window lands in its
    // new place in the order by itself.
    final updated = [..._state.project.captions.lines];
    // The index may have shifted if lines were added while the
    // dialog was open — guard rather than guess.
    if (index >= updated.length) return;
    updated[index] = stored;
    _state.setCaptions(
      _state.project.captions.copyWith(lines: updated),
    );
  }

  // The Auto captions flow (wave 68): opens the listening
  // sheet over the Captions panel. The sheet owns the whole
  // flow — the language, the replace choice, the listening,
  // the storing (one undo step) — and answers with how many
  // cues it made, which this screen announces; a sheet
  // dismissed without a finished listen answers nothing and
  // nothing is announced (or changed).
  Future<void> _openAutoCaptions() async {
    // The sheet, answering the made cues' count on success.
    final made = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      // Drag-to-dismiss is off while a listen could be
      // running (the Layout sheet's lesson): the sheet rests
      // through its own buttons, and closing it mid-listen
      // cancels the listen (see the sheet's dispose).
      enableDrag: false,
      builder: (sheetContext) => _AutoCaptionsSheet(
        state: _state,
        recognizer: _captionRecognizer,
      ),
    );
    // Dismissed without a listen, or the screen is gone:
    // nothing to announce.
    if (made == null || !mounted) return;
    // The outcome, in plain words: what was made, and that
    // every line can be fixed by hand (a listener mishears
    // names — the panel is the correction, by design).
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Auto captions made $made line${made == 1 ? '' : 's'}. '
          'Tap any line to fix a word.',
        ),
      ),
    );
  }

  // The playhead's position on the project timeline, in
  // export time, for the Sound effects library's Add: the
  // selected clip's start plus the playhead's offset inside
  // it (the frame-save conversion — the bar's own reading of
  // where the preview stands), pinned into the project. With
  // no clip selected there is no playhead to speak of: the
  // start of the project is the honest answer.
  Duration _sfxPlayhead() {
    // The clip the preview stands on.
    final selected = _state.selectedClip;
    if (selected == null) return Duration.zero;
    // The clip's start plus the playhead inside it.
    var at = _state.clipStartOffset(selected) +
        _frameOutputOffsetFor(selected);
    // Pinned into the project, like every position here.
    if (at < Duration.zero) at = Duration.zero;
    if (at > _state.project.totalDuration) {
      at = _state.project.totalDuration;
    }
    return at;
  }

  // The platform route behind the library's own-sound picker
  // seam: the system file picker in audio mode.
  Future<SfxFilePick?> _pickSfxSoundFromFiles() async {
    // file_picker with the audio type: audio files only.
    final files = await FilePicker.pickFiles(type: FileType.audio);
    // The user cancelled the picker: nothing to do.
    if (files.isEmpty) return null;
    // The one chosen file (single pick — one sound per add).
    final file = files.first;
    // Path of the picked file (null on platforms that stream
    // bytes).
    final path = file.path;
    if (path == null) {
      // No usable file came back: say so plainly instead of
      // shelving a sound the app could never read (the
      // _pickMusic wording, kept the same).
      if (!mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not use ${file.name} as a sound')),
      );
      return null;
    }
    // The pick: path + display name (the probe runs in the
    // sheet's flow).
    return (path: path, name: file.name);
  }

  // The Ask flow (wave 77): the quick-commands sheet
  // over the editor. The sheet matches the typed job
  // against the fixed command set (models/
  // ask_commands.dart) and shows the picked tool in
  // words before anything runs; its "Do it" answers
  // with the intent, and the dispatch below opens the
  // very flow that tool's own button opens — Ask adds
  // the routing, never a second implementation, and
  // never skips a tool's own confirmation.
  //
  // Two commands cannot run inside a project —
  // PlayCut and the Teleprompter are Home doors that
  // START projects — so the sheet marks them with
  // their reason instead of offering a dead "Do it".
  Future<void> _openAsk() async {
    // The sheet's answer: the intent its "Do it"
    // chose, or null every other way out.
    final intent = await showModalBottomSheet<AskIntent>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => AskSheet(
        // The whole set stands in the list; the
        // reasons below carry the two Home doors.
        commands: askCommands,
        // The common jobs as one-tap chips.
        chipIntents: const [
          AskIntent.perfectCuts,
          AskIntent.autoCaptions,
          AskIntent.cutSilences,
          AskIntent.autoSfx,
          AskIntent.postGenerator,
          AskIntent.personCutout,
          AskIntent.export,
          AskIntent.volume,
        ],
        // Undo and Redo run in place (see below).
        onRunInPlace: _runAskInPlace,
        unavailableReasons: const {
          AskIntent.clipper: 'PlayCut is a Home door '
              '\u2014 it starts a new project from a '
              'link. Back out to Home and tap the '
              'PlayCut card.',
          AskIntent.teleprompter: 'The Teleprompter is '
              'a Home door \u2014 it records a new '
              'project. Back out to Home and tap the '
              'Teleprompter card.',
        },
      ),
    );
    // Closed without a choice, or the screen is gone:
    // nothing to route.
    if (intent == null || !mounted) return;
    await _dispatchAskIntent(intent);
  }

  // Ask's in-place commands (wave 77): Undo and Redo
  // have no screen to open, so the sheet runs them
  // through this hand against the editor's real state
  // and stands the outcome as its status line. Every
  // other intent is a navigation and never arrives
  // here (the sheet pops with it instead).
  Future<String> _runAskInPlace(AskIntent intent) async {
    switch (intent) {
      case AskIntent.undo:
        // Nothing stands to take back: say so, change
        // nothing.
        if (!_state.canUndo) {
          return 'Nothing to undo yet \u2014 no change '
              'stands to take back.';
        }
        _state.undo();
        return 'Undone \u2014 the last change is '
            'reversed. Ask for Redo to put it back.';
      case AskIntent.redo:
        // Nothing was taken back: say so.
        if (!_state.canRedo) {
          return 'Nothing to redo \u2014 Undo has not '
              'taken anything back.';
        }
        _state.redo();
        return 'Redone \u2014 the change is back in '
            'place.';
      default:
        // Unreachable by the sheet's contract; the
        // honest sentence if it ever happens.
        return 'That job opens its tool \u2014 tap Do '
            'it and Ask will take you there.';
    }
  }

  // Routes one chosen Ask intent into its real flow —
  // the same methods the tools' own buttons call.
  // Shared by the editor's Ask sheet and by an intent
  // that rode in from Home (see initState). Flows
  // that would refuse silently from here (Perfect
  // Cuts and Person Cutout with no clip selected, an
  // export with nothing to export) speak their
  // refusal as a snackbar instead, so an Ask tap is
  // always answered in words.
  Future<void> _dispatchAskIntent(AskIntent intent) async {
    switch (intent) {
      case AskIntent.perfectCuts:
        // The review needs its clip (its own button
        // only stands when one is selected).
        if (_state.selectedClip == null) {
          _askRefusal('Select a clip on the timeline '
              'first \u2014 Perfect Cuts reviews the '
              'selected clip.');
          return;
        }
        await _openPerfectCuts();
      case AskIntent.cutSilences:
      case AskIntent.volume:
      case AskIntent.music:
        // All three live in the Audio panel: Cut
        // Silences' list, the volume slider and Add
        // music stand there together.
        if (_openPanel != _ToolPanel.audio) {
          _togglePanel(_ToolPanel.audio);
        }
      case AskIntent.autoCaptions:
        await _openAutoCaptions();
      case AskIntent.editCaptions:
        // The Captions panel, the tool line's own
        // route.
        if (_openPanel != _ToolPanel.captions) {
          _togglePanel(_ToolPanel.captions);
        }
      case AskIntent.autoSfx:
        await _openAutoSfx();
      case AskIntent.sfxLibrary:
        await _openSfxLibrary();
      case AskIntent.postGenerator:
        await _openPostGenerator();
      case AskIntent.personCutout:
        // The bake needs its clip, like Perfect Cuts.
        if (_state.selectedClip == null) {
          _askRefusal('Select a clip on the timeline '
              'first \u2014 Person Cutout works on the '
              'selected clip.');
          return;
        }
        await _openCutoutSheet();
      case AskIntent.export:
        // Nothing on the timeline: the header Export
        // button is greyed for the same reason; Ask
        // says it in words.
        if (_state.project.isEmpty) {
          _askRefusal('Add a clip first \u2014 there '
              'is nothing to export yet.');
          return;
        }
        await _export();
      case AskIntent.undo:
      case AskIntent.redo:
        // In-place commands: the sheet runs them
        // itself (see _runAskInPlace); they never
        // arrive here.
        return;
      case AskIntent.clipper:
      case AskIntent.teleprompter:
        // Home doors: the editor's sheet marks them
        // with their reason, so they never arrive
        // here either.
        return;
    }
  }

  // An Ask refusal, spoken where the user stands: the
  // plain-words snackbar the app's other refusals use.
  void _askRefusal(String words) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(words)),
    );
  }

  // The Sound effects library flow (wave 70): opens the
  // library sheet over the Audio panel. The sheet owns the
  // browsing — categories, search, previews, My Sounds — and
  // places sounds through the callback handed in here, which
  // lands them in the state at the playhead read NOW (one
  // undo step per placement, EditorState.addSound). The
  // panel's placed list below is the standing record of what
  // the sheet added.
  Future<void> _openSfxLibrary() async {
    // The moment sounds will land at, read as the sheet opens.
    final playhead = _sfxPlayhead();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SfxLibrarySheet(
        sfxService: _sfxService,
        mySoundsStore: _mySoundsStore,
        previewPlayerFactory:
            widget.sfxPreviewPlayerFactory ?? VideoSfxPreviewPlayer.new,
        pickSoundFile: widget.sfxSoundPicker ?? _pickSfxSoundFromFiles,
        probe: _probe,
        playhead: playhead,
        onAdd: ({required path, required name, required duration}) =>
            _state.addSound(
          path: path,
          name: name,
          at: playhead,
          duration: duration,
        ),
      ),
    );
  }

  // Opens the Animated Stickers studio (wave 78) as a modal
  // sheet over the editor — a guest handed everything it
  // needs (the _openSfxLibrary pattern): the sticker
  // service, the playhead moment (where a new sticker
  // lands), the project's length and frame shape, the
  // current placements, and the three state callbacks.
  // Each callback is exactly one undo step in the state;
  // the sheet mirrors the placements itself, so it never
  // needs this screen to rebuild it.
  Future<void> _openAnimatedStickers() async {
    // The moment a new sticker will land at, and the
    // project's shape for the stage, read as the sheet
    // opens.
    final playhead = _sfxPlayhead();
    final size = _state.project.canvasSize();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => AnimatedStickerSheet(
        service: _animatedStickerService,
        playhead: playhead,
        projectDuration: _state.project.totalDuration,
        frameAspect: size.height == 0 ? 1 : size.width / size.height,
        stickers: _state.project.animatedStickers,
        onAdd: ({
          required spec,
          required placedPath,
          required position,
          required freeX,
          required freeY,
          required sizePercent,
        }) =>
            _state.addAnimatedSticker(
          spec: spec,
          renderPath: placedPath,
          at: playhead,
          position: position,
          freeX: freeX,
          freeY: freeY,
          sizePercent: sizePercent,
        ),
        onUpdate: _state.updateAnimatedSticker,
        onRemove: _state.removeAnimatedSticker,
      ),
    );
  }

  // The Sticker panel: the project's ONE sticker, in three
  // groups — the emoji grid, the graphic "Badges" (LIKE /
  // SUBSCRIBE / SHARE pills, drawn by the same PNG renderer as
  // the title), and "My stickers": the user's OWN photos,
  // imported onto a shelf in the app's storage (wave 39).
  // Choosing in any group replaces the other groups' choice:
  // one sticker per project. Under the groups, the same
  // position / size / timing choices the title has, in the same
  // segmented style, and a Remove button that clears the
  // sticker. A tall panel, so it gets the capped scroll like
  // the others.
  Widget _buildStickerPanel() {
    // The sticker currently stored on the project.
    final sticker = _state.project.sticker;
    // The project's logo placement (My Brand): where the kit's
    // logo file sits on the frame, when it sits at all.
    final logo = _state.project.logo;
    // The theme accent, used to mark the chosen cell.
    final accent = Theme.of(context).colorScheme.primary;
    // The most height the panel content may take (the same maths
    // as the Text panel).
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('sticker-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Sticker'),
            // The emoji group label.
            const Text(
              'Emoji',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            // The emoji grid: one tappable glyph per cell, 6 to a
            // row. The chosen one carries the accent outline (and
            // only while no badge is chosen — one sticker total).
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate:
                  const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 6,
                crossAxisSpacing: 6,
                mainAxisSpacing: 6,
                childAspectRatio: 1,
              ),
              itemCount: stickerEmojiChoices.length,
              itemBuilder: (context, index) {
                // The emoji this cell stands for.
                final emoji = stickerEmojiChoices[index];
                // True when this emoji is the project's sticker
                // (no badge and no photo chosen — one sticker).
                final isSelected = sticker.badge == null &&
                    sticker.imagePath.isEmpty &&
                    sticker.emoji == emoji;
                return InkWell(
                  onTap: () => _state.setSticker(
                    sticker.copyWith(
                      emoji: emoji,
                      clearBadge: true,
                      clearImage: true,
                    ),
                  ),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    decoration: BoxDecoration(
                      color: isSelected
                          ? accent.withValues(alpha: 0.25)
                          : Colors.white10,
                      border: Border.all(
                        color: isSelected ? accent : Colors.white24,
                        width: isSelected ? 2 : 1,
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Center(
                      child: Text(
                        emoji,
                        style: const TextStyle(fontSize: 24),
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 10),
            // The badges group label.
            const Text(
              'Badges',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            // The badge grid: one pill per badge, drawn here in the
            // badge's own colour with its words in bold white — a
            // faithful preview of the PNG the export will draw.
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate:
                  const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8,
                childAspectRatio: 1.9,
              ),
              itemCount: StickerBadge.values.length,
              itemBuilder: (context, index) {
                // The badge this pill stands for.
                final badge = StickerBadge.values[index];
                // True when this badge is the project's sticker.
                final isSelected = sticker.badge == badge;
                return InkWell(
                  onTap: () => _state.setSticker(
                    sticker.copyWith(
                      emoji: '',
                      badge: badge,
                      clearImage: true,
                    ),
                  ),
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Color(badge.argb),
                      border: Border.all(
                        color: isSelected ? accent : Colors.transparent,
                        width: 2,
                      ),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Center(
                      child: Text(
                        badge.text,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 10),
            // My stickers: the user's OWN photos as stickers
            // (wave 39) — a shelf of copies in the app's own
            // storage, so a chosen sticker never points at a
            // picker path the system may clear.
            const Text(
              'My stickers',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            // The shelf's thumbnails, newest first: a tap
            // chooses that photo as the project's sticker (one
            // undo step), its ✕ (or a long-press) removes the
            // copy from the shelf. The chosen one carries the
            // accent outline, like every other group here.
            if (_myStickers.isNotEmpty) ...[
              Wrap(
                // A key so tests can address the shelf directly.
                key: const ValueKey<String>('my-stickers-shelf'),
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final path in _myStickers)
                    MyStickerTile(
                      path: path,
                      selected: sticker.imagePath == path,
                      accent: accent,
                      onChoose: () => _state.setSticker(
                        sticker.copyWith(
                          emoji: '',
                          clearBadge: true,
                          imagePath: path,
                        ),
                      ),
                      onDelete: () => unawaited(_deleteMySticker(path)),
                    ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            // Add: pick a photo and copy it onto the shelf (it
            // is chosen as the sticker in the same step — see
            // _addMySticker).
            OutlinedButton.icon(
              // A key so tests can address the button directly.
              key: const ValueKey<String>('my-sticker-add'),
              onPressed: () => unawaited(_addMySticker()),
              icon: const Icon(Icons.add_photo_alternate_outlined),
              label: const Text('Add a sticker photo'),
            ),
            const SizedBox(height: 4),
            // The shelf's printed rules: the cap (the oldest
            // copy leaves when it is full) and where the copies
            // live, said before either can surprise anyone.
            const Text(
              'Your photos, copied into the app so they are '
              'always here. Up to ${AppMyStickersStore.maxStickers} '
              'sticker photos — when the shelf is full, the '
              'oldest one is removed.',
              style: TextStyle(fontSize: 12, color: Colors.white60),
            ),
            // The section's outcome line (a failed add's real
            // reason), only while there is one to show.
            if (_myStickerMessage.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                _myStickerMessage,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 6),
            // Position: where the sticker sits on the frame.
            SegmentedButton<TitlePosition>(
              segments: const [
                ButtonSegment(value: TitlePosition.top, label: Text('Top')),
                ButtonSegment(
                    value: TitlePosition.center, label: Text('Center')),
                ButtonSegment(
                    value: TitlePosition.bottom, label: Text('Bottom')),
              ],
              selected: {sticker.position},
              onSelectionChanged: (s) => _state.setSticker(
                _state.project.sticker.copyWith(position: s.first),
              ),
            ),
            const SizedBox(height: 6),
            // Size: how big the sticker is drawn.
            SegmentedButton<TitleSize>(
              segments: const [
                ButtonSegment(value: TitleSize.small, label: Text('Small')),
                ButtonSegment(
                    value: TitleSize.medium, label: Text('Medium')),
                ButtonSegment(value: TitleSize.large, label: Text('Large')),
              ],
              selected: {sticker.size},
              onSelectionChanged: (s) => _state.setSticker(
                _state.project.sticker.copyWith(size: s.first),
              ),
            ),
            const SizedBox(height: 6),
            // Timing: how long the sticker stays on screen.
            SegmentedButton<TitleTiming>(
              segments: const [
                ButtonSegment(
                    value: TitleTiming.wholeVideo,
                    label: Text('Whole video')),
                ButtonSegment(
                    value: TitleTiming.first3s, label: Text('First 3s')),
                ButtonSegment(
                    value: TitleTiming.first5s, label: Text('First 5s')),
              ],
              selected: {sticker.timing},
              onSelectionChanged: (s) => _state.setSticker(
                _state.project.sticker.copyWith(timing: s.first),
              ),
            ),
            const SizedBox(height: 10),
            // Movement: the sticker's keyframe track, offered as
            // named Moves — the Text panel's Movement section, the
            // sticker's own move set (models/motion_track.dart).
            // One tap writes the whole track against the sticker's
            // position and timing window as they stand now; Still
            // clears it. An action, not a state, like the title's.
            const Text(
              'Movement',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Wrap(
              // A key so tests can address the move row directly.
              key: const ValueKey<String>('sticker-moves'),
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final move in StickerMove.values)
                  OutlinedButton(
                    // A key so tests can address one move directly.
                    key: ValueKey<String>('sticker-move-${move.name}'),
                    onPressed: () {
                      // The move's track, authored against the
                      // sticker's position and window as they
                      // stand (null for Still — the clearing move).
                      final track = stickerMoveTrack(
                        move,
                        position: sticker.position,
                        windowSeconds: titleWindowSeconds(
                          sticker.timing,
                          _state.project.totalDuration.inMilliseconds /
                              1000,
                        ),
                      );
                      // One setSticker = one undo step, whichever
                      // way the tap goes.
                      _state.setSticker(
                        track == null
                            ? sticker.copyWith(clearMotion: true)
                            : sticker.copyWith(motion: track),
                      );
                    },
                    child: Text(move.label),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            // The scope note, the sticker's equivalent of the
            // title's: while a movement is on, the track — not
            // the position above — decides where the sticker sits.
            const Text(
              "A movement replaces the sticker's position while "
              'it is on.',
              style: TextStyle(fontSize: 12, color: Colors.white60),
            ),
            const SizedBox(height: 6),
            // Make my own: the key editor for a hand-built
            // track (wave 37) — the Text panel's section, the
            // sticker's own seed (its position and window as
            // they stand now) and its own setter.
            _CustomMoveSection(
              // A key so tests can address the section itself.
              key: const ValueKey<String>('sticker-custom-move-section'),
              prefix: 'sticker',
              motion: sticker.motion,
              position: sticker.position,
              windowSeconds: titleWindowSeconds(
                sticker.timing,
                _state.project.totalDuration.inMilliseconds / 1000,
              ),
              onApply: (track) => _state.setSticker(
                sticker.copyWith(motion: track),
              ),
            ),
            // Remove: back to no sticker at all (default choices
            // too). Greyed out when there is no sticker.
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: sticker.hasSticker
                    ? () => _state.setSticker(const StickerSettings())
                    : null,
                child: const Text('Remove sticker'),
              ),
            ),
            // Animated stickers (wave 78) — a SEPARATE thing
            // from the one still sticker above: short looping
            // animations the app draws itself (the user's own
            // words in an animated style, or one of the drawn
            // shelf graphics), placed on the timeline at a
            // moment each, as many as the video wants. The
            // studio opens as a sheet (the sheets' rule); the
            // line under the heading says how many are placed,
            // so the panel tells the truth at a glance.
            const SizedBox(height: 10),
            // The section label.
            const Text(
              'Animated stickers',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            // What they are, in one line.
            const Text(
              'Your own words, animated — or a drawn picture '
              'from the shelf. Made by the app itself, placed '
              'where you want, for as long as you want.',
            ),
            const SizedBox(height: 6),
            // How many sit on this video right now.
            Text(
              _state.project.animatedStickers.isEmpty
                  ? 'None placed yet.'
                  : '${_state.project.animatedStickers.length} '
                      'placed on this video.',
              style: const TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 6),
            // The studio's door.
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const ValueKey<String>('sticker-animated-open'),
                onPressed: () => _openAnimatedStickers(),
                icon: const Icon(Icons.animation, size: 18),
                label: const Text('Open the sticker studio'),
              ),
            ),
            // My logo — the brand kit's logo, placed on this
            // project. The section exists ONLY when the kit
            // holds a logo (set in My Brand); the tile turns the
            // placement on, and the corner / size / see-through
            // choices below shape it. The logo is its own
            // overlay, over the sticker too (the export draws it
            // last) — it is not a sticker and never replaces one.
            if (_brandKit.hasLogo) ...[
              const SizedBox(height: 10),
              // The section label.
              const Text(
                'My logo',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              // The tile: the logo's own picture (or a broken
              // picture stand-in — a kit whose file has left the
              // phone still shows the section, and exports simply
              // skip the logo) beside its on/off state. A tap
              // toggles the placement.
              InkWell(
                // A key so tests can address the tile directly.
                key: const ValueKey<String>('my-logo-tile'),
                onTap: () => _state.setLogo(
                  logo.copyWith(enabled: !logo.enabled),
                ),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: logo.enabled
                        ? accent.withValues(alpha: 0.25)
                        : Colors.white10,
                    border: Border.all(
                      color: logo.enabled ? accent : Colors.white24,
                      width: logo.enabled ? 2 : 1,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      // The logo picture itself, small.
                      Image.file(
                        File(_brandKit.logoPath!),
                        width: 56,
                        height: 40,
                        fit: BoxFit.contain,
                        // A file that cannot decode shows a plain
                        // stand-in, never an error box.
                        errorBuilder: (_, _, _) => const SizedBox(
                          width: 56,
                          height: 40,
                          child: Icon(Icons.image_not_supported_outlined),
                        ),
                      ),
                      const SizedBox(width: 10),
                      // The state in words.
                      Expanded(
                        child: Text(
                          logo.enabled
                              ? 'On this video'
                              : 'Tap to put your logo on this video',
                        ),
                      ),
                      // The switch state, drawn.
                      Icon(
                        logo.enabled
                            ? Icons.check_circle
                            : Icons.circle_outlined,
                      ),
                    ],
                  ),
                ),
              ),
              // The placement choices, live only while the logo
              // is on this project.
              if (logo.enabled) ...[
                const SizedBox(height: 8),
                // Corner: which corner of the frame it sits in.
                SegmentedButton<LogoPosition>(
                  // A key so tests can address the row directly.
                  key: const ValueKey<String>('logo-position'),
                  segments: const [
                    ButtonSegment(
                      value: LogoPosition.topLeft,
                      label: Text('Top left'),
                    ),
                    ButtonSegment(
                      value: LogoPosition.topRight,
                      label: Text('Top right'),
                    ),
                    ButtonSegment(
                      value: LogoPosition.bottomLeft,
                      label: Text('Bottom left'),
                    ),
                    ButtonSegment(
                      value: LogoPosition.bottomRight,
                      label: Text('Bottom right'),
                    ),
                  ],
                  selected: {logo.position},
                  onSelectionChanged: (s) => _state.setLogo(
                    _state.project.logo.copyWith(position: s.first),
                  ),
                ),
                const SizedBox(height: 6),
                // Size: how wide the logo is drawn, as a share
                // of the frame's width.
                Row(
                  children: [
                    // The control's name, the panel's width.
                    const SizedBox(width: 92, child: Text('Size')),
                    // The slider itself.
                    Expanded(
                      child: Slider(
                        // A key so tests can address the slider.
                        key: const ValueKey<String>('logo-size'),
                        value: logo.sizePercent.toDouble(),
                        min: LogoSettings.sizeMin.toDouble(),
                        max: LogoSettings.sizeMax.toDouble(),
                        divisions: 35,
                        onChanged: (v) => _state.setLogo(
                          _state.project.logo
                              .copyWith(sizePercent: v.round()),
                        ),
                      ),
                    ),
                    // The live value, as a percentage.
                    SizedBox(
                      width: 44,
                      child: Text(
                        '${logo.sizePercent}%',
                        textAlign: TextAlign.right,
                      ),
                    ),
                  ],
                ),
                // See-through: how solid the logo is drawn —
                // 100 is fully solid, lower lets the picture show
                // through.
                Row(
                  children: [
                    // The control's name, the panel's width.
                    const SizedBox(width: 92, child: Text('See-through')),
                    // The slider itself: it reads as OPACITY
                    // (100 = solid), the stored field's own scale.
                    Expanded(
                      child: Slider(
                        // A key so tests can address the slider.
                        key: const ValueKey<String>('logo-opacity'),
                        value: logo.opacity.toDouble(),
                        min: 0,
                        max: 100,
                        divisions: 20,
                        onChanged: (v) => _state.setLogo(
                          _state.project.logo.copyWith(opacity: v.round()),
                        ),
                      ),
                    ),
                    // The live value, as a percentage.
                    SizedBox(
                      width: 44,
                      child: Text(
                        '${logo.opacity}%',
                        textAlign: TextAlign.right,
                      ),
                    ),
                  ],
                ),
                const Text(
                  '100% is fully solid. Lower numbers let the '
                  'picture show through.',
                  style: TextStyle(fontSize: 12, color: Colors.white60),
                ),
                // Take it off: the placement goes, the kit keeps
                // its logo for the next project.
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => _state.setLogo(
                      logo.copyWith(enabled: false),
                    ),
                    child: const Text('Take logo off'),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  // The Overlay panel: the project's ONE picture-in-picture
  // overlay — an extra video or photo laid over the video for
  // part of its length. With no file chosen, the panel offers
  // one Add button; with one, the file's name and the shaping
  // choices: where it sits (the logo's four corners plus the
  // centre, as one segmented row of direction glyphs with the
  // chosen spot named in words under it — five text labels
  // would not fit a phone's width), a Free place pair of
  // sliders that can put its centre anywhere on the frame,
  // how big, how see-through, how it mixes, a Move row (the
  // named keyframe moves, with the shared key editor under
  // it), the background removal for videos, and its window
  // on the timeline (a Start slider, and a Length slider or
  // the "To the end" switch). A tall panel, so it gets the
  // capped scroll like the others.
  Widget _buildOverlayPanel() {
    // The overlay currently stored on the project.
    final overlay = _state.project.overlay;
    // The project's total length in seconds (the window
    // sliders' upper bound).
    final totalSec = _state.project.totalDuration.inMilliseconds / 1000;
    // The most height the panel content may take (the tall
    // panels' shared maths: the screen minus the fixed chrome,
    // with a floor so it never vanishes).
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;
    // The Start slider's range: the whole timeline (a nominal
    // second when the project is empty, so the slider stays
    // valid before any clip exists).
    final startMax = totalSec > 0 ? totalSec : 1.0;
    // The Length slider's range: what is left of the timeline
    // from the start, never below the model's shortest stay.
    final rawLengthMax = totalSec - _ovlStartSec;
    final lengthMax = rawLengthMax < OverlaySettings.durationMin
        ? OverlaySettings.durationMin
        : rawLengthMax;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('overlay-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Overlay'),
            // What this tool holds, in one plain line.
            const Text('One overlay at a time. It sits above your video.'),
            const SizedBox(height: 10),
            if (overlay.sourcePath == null)
              // No file yet: the one action this panel offers.
              FilledButton.icon(
                // A key so tests can address the button directly.
                key: const ValueKey<String>('overlay-add'),
                onPressed: _pickOverlay,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: const Text('Add overlay video or photo'),
              )
            else ...[
              // The chosen file's name (the path itself stays
              // invisible — users get names, not paths).
              Text(
                overlay.sourcePath!.split('/').last,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              // Position: where the overlay sits on the frame,
              // named in words so the glyph row below is never
              // a guess.
              Text('Position: ${overlay.position.label}'),
              const SizedBox(height: 6),
              // The five spots as one segmented row of direction
              // glyphs (see the panel's header note).
              SegmentedButton<OverlayPosition>(
                // A key so tests can address the row directly.
                key: const ValueKey<String>('overlay-position'),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: OverlayPosition.topLeft,
                    icon: Icon(Icons.north_west),
                    tooltip: 'Top left',
                  ),
                  ButtonSegment(
                    value: OverlayPosition.topRight,
                    icon: Icon(Icons.north_east),
                    tooltip: 'Top right',
                  ),
                  ButtonSegment(
                    value: OverlayPosition.center,
                    icon: Icon(Icons.center_focus_strong),
                    tooltip: 'Centre',
                  ),
                  ButtonSegment(
                    value: OverlayPosition.bottomLeft,
                    icon: Icon(Icons.south_west),
                    tooltip: 'Bottom left',
                  ),
                  ButtonSegment(
                    value: OverlayPosition.bottomRight,
                    icon: Icon(Icons.south_east),
                    tooltip: 'Bottom right',
                  ),
                ],
                selected: {overlay.position},
                onSelectionChanged: (s) => _state.setOverlay(
                  // Picking a named spot CLEARS any free place:
                  // the spot rules again. This setter is the
                  // one place that rule lives.
                  _state.project.overlay.copyWith(
                    position: s.first,
                    clearFreePlace: true,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              // Free place: anywhere on the frame, not just
              // the five spots — two sliders for where the
              // overlay's CENTRE sits, as percents of the
              // frame. They start from the overlay's effective
              // centre (the named spot's centre while no free
              // place is stored), so the first drag moves from
              // where the overlay already sits; lifting the
              // finger stores BOTH halves together (one undo
              // step per drag — the chroma slider's habit).
              const Text('Free place'),
              // The standing truth while a free place is
              // stored: the exact spot, in plain words (the
              // slider positions, which mirror the stored
              // centre between drags).
              if (overlay.hasFreePlace)
                Text(
                  'Free place — ${_ovlFreeX.round()}% across, '
                  '${_ovlFreeY.round()}% down.',
                ),
              // Across: the centre's share of the frame width.
              Row(
                children: [
                  // The control's name, the panel's width.
                  const SizedBox(width: 92, child: Text('Across')),
                  // The slider itself.
                  Expanded(
                    child: Slider(
                      // A key so tests can address the slider.
                      key: const ValueKey<String>('overlay-free-x'),
                      value: _ovlFreeX.clamp(
                        OverlaySettings.freeMin * 100,
                        OverlaySettings.freeMax * 100,
                      ),
                      min: OverlaySettings.freeMin * 100,
                      max: OverlaySettings.freeMax * 100,
                      divisions: 90,
                      onChanged: (v) => setState(() {
                        _ovlDragging = true;
                        _ovlFreeX = v;
                      }),
                      onChangeEnd: (v) {
                        _state.setOverlay(
                          _state.project.overlay.copyWith(
                            freeX: _ovlFreeX / 100,
                            freeY: _ovlFreeY / 100,
                          ),
                        );
                        _ovlDragging = false;
                      },
                    ),
                  ),
                  // The live value, as a percentage.
                  SizedBox(
                    width: 44,
                    child: Text(
                      '${_ovlFreeX.round()}%',
                      textAlign: TextAlign.right,
                    ),
                  ),
                ],
              ),
              // Down: the centre's share of the frame height.
              Row(
                children: [
                  // The control's name, the panel's width.
                  const SizedBox(width: 92, child: Text('Down')),
                  // The slider itself.
                  Expanded(
                    child: Slider(
                      // A key so tests can address the slider.
                      key: const ValueKey<String>('overlay-free-y'),
                      value: _ovlFreeY.clamp(
                        OverlaySettings.freeMin * 100,
                        OverlaySettings.freeMax * 100,
                      ),
                      min: OverlaySettings.freeMin * 100,
                      max: OverlaySettings.freeMax * 100,
                      divisions: 90,
                      onChanged: (v) => setState(() {
                        _ovlDragging = true;
                        _ovlFreeY = v;
                      }),
                      onChangeEnd: (v) {
                        _state.setOverlay(
                          _state.project.overlay.copyWith(
                            freeX: _ovlFreeX / 100,
                            freeY: _ovlFreeY / 100,
                          ),
                        );
                        _ovlDragging = false;
                      },
                    ),
                  ),
                  // The live value, as a percentage.
                  SizedBox(
                    width: 44,
                    child: Text(
                      '${_ovlFreeY.round()}%',
                      textAlign: TextAlign.right,
                    ),
                  ),
                ],
              ),
              // Back to the grid: offered only while a free
              // place is stored — it drops the free place and
              // the named spot above rules again.
              if (overlay.hasFreePlace)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    // A key so tests can address the button.
                    key: const ValueKey<String>('overlay-free-clear'),
                    onPressed: () => _state.setOverlay(
                      _state.project.overlay
                          .copyWith(clearFreePlace: true),
                    ),
                    child: const Text('Back to the grid'),
                  ),
                ),
              const SizedBox(height: 6),
              // Size: how wide the overlay is drawn, as a share
              // of the frame's width (the logo section's slider
              // shape — a live commit per change).
              Row(
                children: [
                  // The control's name, the panel's width.
                  const SizedBox(width: 92, child: Text('Size')),
                  // The slider itself.
                  Expanded(
                    child: Slider(
                      // A key so tests can address the slider.
                      key: const ValueKey<String>('overlay-size'),
                      value: overlay.sizePercent.toDouble(),
                      min: OverlaySettings.sizeMin.toDouble(),
                      max: OverlaySettings.sizeMax.toDouble(),
                      divisions: 70,
                      onChanged: (v) => _state.setOverlay(
                        _state.project.overlay
                            .copyWith(sizePercent: v.round()),
                      ),
                    ),
                  ),
                  // The live value, as a percentage.
                  SizedBox(
                    width: 44,
                    child: Text(
                      '${overlay.sizePercent}%',
                      textAlign: TextAlign.right,
                    ),
                  ),
                ],
              ),
              // See-through: how solid the overlay is drawn —
              // 100 is fully solid, lower lets the video show
              // through (the logo section's slider shape).
              Row(
                children: [
                  // The control's name, the panel's width.
                  const SizedBox(width: 92, child: Text('See-through')),
                  // The slider itself: it reads as OPACITY
                  // (100 = solid), the stored field's own scale.
                  Expanded(
                    child: Slider(
                      // A key so tests can address the slider.
                      key: const ValueKey<String>('overlay-opacity'),
                      value: overlay.opacity.toDouble(),
                      min: 0,
                      max: 100,
                      divisions: 20,
                      onChanged: (v) => _state.setOverlay(
                        _state.project.overlay.copyWith(opacity: v.round()),
                      ),
                    ),
                  ),
                  // The live value, as a percentage.
                  SizedBox(
                    width: 44,
                    child: Text(
                      '${overlay.opacity}%',
                      textAlign: TextAlign.right,
                    ),
                  ),
                ],
              ),
              const Text(
                '100% is fully solid. Lower numbers let the '
                'video show through.',
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
              const SizedBox(height: 8),
              // How it mixes: the overlay laid down plainly
              // (Normal), or blended with the video under it —
              // Multiply darkens the picture through the
              // overlay's colours, Screen lightens it. The
              // choice is one tap, like the position's (a
              // segmented row in the chroma colour row's
              // shape), and it rides every export until
              // changed. It stands for photos too — only the
              // background removal below is video-only.
              const Text('How it mixes'),
              const SizedBox(height: 6),
              SegmentedButton<OverlayBlend>(
                // A key so tests can address the row directly.
                key: const ValueKey<String>('overlay-blend'),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: OverlayBlend.normal,
                    label: Text('Normal'),
                  ),
                  ButtonSegment(
                    value: OverlayBlend.multiply,
                    label: Text('Multiply'),
                  ),
                  ButtonSegment(
                    value: OverlayBlend.screen,
                    label: Text('Screen'),
                  ),
                ],
                selected: {overlay.blend},
                onSelectionChanged: (s) => _state.setOverlay(
                  _state.project.overlay.copyWith(blend: s.first),
                ),
              ),
              const SizedBox(height: 10),
              // Move: the overlay's keyframe track, offered as
              // named Moves — the Text panel's Movement
              // section for the picture-in-picture (models/
              // motion_track.dart). One tap writes the whole
              // track against the overlay's resting centre
              // (its spot's centre, or its free place) and its
              // window as they stand NOW, so changing the spot
              // or the window afterwards does not re-author
              // the move — pick the move again and it does.
              // Still clears the track. A move is an action,
              // not a state (the title's rule): no chip stays
              // lit, the track simply sits on the overlay
              // until another move replaces it.
              const Text(
                'Move',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Wrap(
                // A key so tests can address the move row
                // directly.
                key: const ValueKey<String>('overlay-moves'),
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final move in OverlayMove.values)
                    OutlinedButton(
                      // A key so tests can address one move
                      // directly.
                      key: ValueKey<String>(
                        'overlay-move-${move.name}',
                      ),
                      onPressed: () {
                        // The move's track, authored against
                        // the overlay's resting centre and
                        // window as they stand (null for
                        // Still — the clearing move).
                        final track = overlayMoveTrack(
                          move,
                          centreX: overlay.effectiveCentre.x,
                          centreY: overlay.effectiveCentre.y,
                          windowSeconds: overlay.endSeconds(
                                totalSec,
                              ) -
                              overlay.startSeconds,
                        );
                        // One setOverlay = one undo step,
                        // whichever way the tap goes.
                        _state.setOverlay(
                          track == null
                              ? overlay.copyWith(clearMotion: true)
                              : overlay.copyWith(motion: track),
                        );
                      },
                      child: Text(move.label),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              // The scope note, said where the choice is made:
              // while a move is on, the track — not the spot
              // or the free place above — decides where the
              // overlay sits.
              const Text(
                'A move replaces the overlay\'s position '
                'while it is on.',
                style: TextStyle(fontSize: 12, color: Colors.white60),
              ),
              const SizedBox(height: 6),
              // Make my own: the key editor for a hand-built
              // track (wave 37). It seeds a custom track from
              // the overlay's resting centre as it stands
              // now, then lists the keys for editing — each
              // change lands through setOverlay, one undo
              // step at a time. Picking a named Move above
              // replaces the track (and folds this section
              // back to its seed button).
              _CustomMoveSection(
                // A key so tests can address the section
                // itself.
                key: const ValueKey<String>(
                  'overlay-custom-move-section',
                ),
                prefix: 'overlay',
                motion: overlay.motion,
                position: TitlePosition.center,
                restCentre: overlay.effectiveCentre,
                windowSeconds:
                    overlay.endSeconds(totalSec) - overlay.startSeconds,
                onApply: (track) => _state.setOverlay(
                  overlay.copyWith(motion: track),
                ),
              ),
              // Background removal (chroma key) — VIDEO overlays
              // only: a photo has no screen to remove, so a photo
              // overlay never sees this section at all.
              if (!overlay.isImage) ...[
                const SizedBox(height: 8),
                // The switch: key the screen colour away, or
                // lay the overlay down exactly as it is.
                Row(
                  children: [
                    // The control's name.
                    const Expanded(
                      child: Text('Remove background (green screen)'),
                    ),
                    // The switch itself.
                    Switch(
                      // A key so tests can address it directly.
                      key: const ValueKey<String>('overlay-chroma'),
                      value: overlay.chromaEnabled,
                      onChanged: (on) => _state.setOverlay(
                        _state.project.overlay
                            .copyWith(chromaEnabled: on),
                      ),
                    ),
                  ],
                ),
                // The key's own controls, offered only while
                // the key is on.
                if (overlay.chromaEnabled) ...[
                  // Which screen colour the overlay was filmed
                  // against.
                  SegmentedButton<ChromaColor>(
                    // A key so tests can address the row.
                    key: const ValueKey<String>('overlay-chroma-color'),
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: ChromaColor.green,
                        label: Text('Green'),
                      ),
                      ButtonSegment(
                        value: ChromaColor.blue,
                        label: Text('Blue'),
                      ),
                    ],
                    selected: {overlay.chromaColor},
                    onSelectionChanged: (s) => _state.setOverlay(
                      _state.project.overlay
                          .copyWith(chromaColor: s.first),
                    ),
                  ),
                  const SizedBox(height: 6),
                  // How much to remove: the key's strength. The
                  // slider moves the local value freely; lifting
                  // the finger applies it (one undo step per
                  // drag — the Start slider's habit).
                  Text(
                    'How much to remove: ${_ovlChromaStrength.round()}%',
                  ),
                  Slider(
                    // A key so tests can address the slider.
                    key: const ValueKey<String>(
                      'overlay-chroma-strength',
                    ),
                    value: _ovlChromaStrength.clamp(
                      OverlaySettings.chromaStrengthMin.toDouble(),
                      OverlaySettings.chromaStrengthMax.toDouble(),
                    ),
                    min: OverlaySettings.chromaStrengthMin.toDouble(),
                    max: OverlaySettings.chromaStrengthMax.toDouble(),
                    divisions: 100,
                    onChanged: (v) => setState(() {
                      _ovlDragging = true;
                      _ovlChromaStrength = v;
                    }),
                    onChangeEnd: (v) {
                      _state.setOverlay(
                        _state.project.overlay
                            .copyWith(chromaStrength: v.round()),
                      );
                      _ovlDragging = false;
                    },
                  ),
                  // The one honest hint about the key.
                  const Text(
                    'Works best on plain green or blue backgrounds.',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.white60,
                    ),
                  ),
                ],
              ],
              const SizedBox(height: 8),
              // Start: when the overlay appears on the timeline.
              // The slider moves the local value freely; lifting
              // the finger applies it (one undo step per drag —
              // the trim sliders' habit).
              Text(
                'Start: ${formatDuration(
                  Duration(milliseconds: (_ovlStartSec * 1000).round()),
                )}',
              ),
              Slider(
                // A key so tests can address the slider.
                key: const ValueKey<String>('overlay-start'),
                value: _ovlStartSec.clamp(0, startMax),
                min: 0,
                max: startMax,
                onChanged: (v) => setState(() {
                  _ovlDragging = true;
                  _ovlStartSec = v;
                }),
                onChangeEnd: (v) {
                  _state.setOverlay(
                    _state.project.overlay.copyWith(startSeconds: v),
                  );
                  _ovlDragging = false;
                },
              ),
              // To the end: the overlay stays until the video
              // does — the stored length is simply unset.
              Row(
                children: [
                  // The choice's name.
                  const Expanded(child: Text('To the end')),
                  // The switch itself.
                  Switch(
                    // A key so tests can address the switch.
                    key: const ValueKey<String>('overlay-to-end'),
                    value: overlay.durationSeconds == null,
                    onChanged: (on) => _state.setOverlay(
                      on
                          ? _state.project.overlay
                              .copyWith(clearDuration: true)
                          : _state.project.overlay.copyWith(
                              // Turning it off stores the length
                              // the slider was showing (the
                              // remaining span, mirrored).
                              durationSeconds: _ovlLengthSec > 0
                                  ? _ovlLengthSec
                                  : _remainingOverlaySeconds(
                                      overlay.startSeconds,
                                    ),
                            ),
                    ),
                  ),
                ],
              ),
              // Length: how long the overlay stays, offered only
              // while a length is set (the switch above owns the
              // "to the end" case). Same drag habit as Start.
              if (overlay.durationSeconds != null) ...[
                Text(
                  'Length: ${formatDuration(
                    Duration(milliseconds: (_ovlLengthSec * 1000).round()),
                  )}',
                ),
                Slider(
                  // A key so tests can address the slider.
                  key: const ValueKey<String>('overlay-length'),
                  value: _ovlLengthSec.clamp(
                    OverlaySettings.durationMin,
                    lengthMax,
                  ),
                  min: OverlaySettings.durationMin,
                  max: lengthMax,
                  onChanged: (v) => setState(() {
                    _ovlDragging = true;
                    _ovlLengthSec = v;
                  }),
                  onChangeEnd: (v) {
                    _state.setOverlay(
                      _state.project.overlay.copyWith(durationSeconds: v),
                    );
                    _ovlDragging = false;
                  },
                ),
              ],
              // Take it off: the file goes and the overlay with
              // it; the spot, size and window stay, ready for
              // the next file (the logo's take-off habit).
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => _state.setOverlay(
                    _state.project.overlay.copyWith(
                      enabled: false,
                      clearSource: true,
                    ),
                  ),
                  child: const Text('Take overlay off'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // The Audio panel: the project's background music. An "Add music"
  // button picks an audio file, and "Use sound from a video" beside
  // it picks a video whose sound alone becomes the music (wave 54 —
  // its name then shows as "Sound from: …", with a Remove button
  // beside it and a one-tap swap to the other kind under it); the
  // Music volume slider sets how loud it
  // plays (live only while a file is chosen); and the Video sound
  // switch keeps or mutes the clips' own sound, with one plain line
  // saying what Off means. Below sit the fades, the Ducking
  // strength, and the volume-envelope point composer. Like the Text
  // panel, the content sits in a height-capped scroll view, so the
  // page itself never scrolls (sal's rule) even on a short screen.
  Widget _buildAudioPanel() {
    // The audio choices currently stored on the project.
    final audio = _state.project.audio;
    // The most height the panel content may take: the screen minus
    // the fixed chrome around it, with a floor so it never vanishes
    // (the same maths as the Text panel).
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('audio-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Audio'),
            // The music file row: the picker buttons when nothing
            // is chosen — an audio file, or a video whose sound
            // alone becomes the music (wave 54) — otherwise the
            // file's name with a Remove button.
            if (!audio.hasMusic)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // The ordinary pick: an audio file as the music.
                  OutlinedButton.icon(
                    onPressed: _pickMusic,
                    icon: const Icon(Icons.music_note),
                    label: const Text('Add music'),
                  ),
                  const SizedBox(height: 4),
                  // The wave-54 pick: a video file — only its
                  // sound becomes the music; its picture never
                  // appears in the finished video.
                  OutlinedButton.icon(
                    onPressed: _pickMusicVideo,
                    icon: const Icon(Icons.movie),
                    label: const Text('Use sound from a video'),
                  ),
                ],
              )
            else ...[
              Row(
                children: [
                  // A note icon marks an audio file; a movie icon
                  // marks a video whose sound is the music.
                  Icon(
                    audio.musicFromVideo
                        ? Icons.movie
                        : Icons.music_note,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  // The chosen file's name, cut with an ellipsis
                  // when it is longer than the row. A video's row
                  // is worded "Sound from:" — only its sound plays.
                  Expanded(
                    child: Text(
                      audio.musicFromVideo
                          ? 'Sound from: ${audio.musicName}'
                          : audio.musicName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  // Remove: back to no music (volume/mute choices stay).
                  TextButton(
                    onPressed: () => _state.clearMusic(),
                    child: const Text('Remove'),
                  ),
                ],
              ),
              // The one-tap swap to the OTHER kind of source:
              // picking replaces the current music in one step,
              // so changing your mind never needs Remove first.
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed:
                      audio.musicFromVideo ? _pickMusic : _pickMusicVideo,
                  child: Text(
                    audio.musicFromVideo
                        ? 'Use a music file instead'
                        : 'Use sound from a video instead',
                  ),
                ),
              ),
            ],
            const SizedBox(height: 4),
            // Music volume: name, slider, live percentage — the
            // filter sliders' row shape. The slider only moves while
            // a music file is chosen; the drag lands in the state
            // when the finger lifts (one undo step per drag).
            Row(
              children: [
                // The control's name, fixed width so rows line up.
                const SizedBox(width: 92, child: Text('Music volume')),
                // The slider itself, taking the middle of the row.
                Expanded(
                  child: Slider(
                    value: _audioVolume.clamp(0.0, 1.0),
                    min: 0,
                    max: 1,
                    divisions: 100,
                    onChangeStart: (_) => _audioDragging = true,
                    onChanged: audio.hasMusic
                        ? (v) => setState(() => _audioVolume = v)
                        : null,
                    onChangeEnd: (v) {
                      // The drag is over BEFORE the value lands in
                      // the state, so the sync that follows may
                      // mirror it back safely.
                      _audioDragging = false;
                      _state.setMusicVolume(v);
                    },
                  ),
                ),
                // The live volume as a percentage, fixed width.
                SizedBox(
                  width: 44,
                  child: Text(
                    '${(_audioVolume * 100).round()}%',
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ),
            // While no song is chosen, say why the slider above is
            // greyed out — a dead control with no reason reads as a
            // bug to a first-time user.
            if (!audio.hasMusic) ...[
              const SizedBox(height: 4),
              const Text(
                'First add a song — then this slider sets how loud '
                'it plays.',
              ),
            ],
            // Video sound: the switch is ON while the clips' own
            // sound is kept, OFF while it is muted.
            Row(
              children: [
                // The control's name, taking the row's left side.
                const Expanded(child: Text('Video sound')),
                // Flipping it stores the mute choice at once.
                Switch(
                  value: !audio.originalMuted,
                  onChanged: (on) => _state.setOriginalMuted(!on),
                ),
              ],
            ),
            // What Off means, in plain words — nobody should have to
            // guess what muting the video's sound does to the export.
            const Text(
              'Off = the finished video keeps only the music '
              '(or silence if no music).',
            ),
            // Music fades: the music eases in over its first second
            // and/or out over its last second instead of starting
            // and stopping dead. The boxes only work while a music
            // file is chosen — a fade with no music would be a dead
            // control (the volume slider's lesson above). Each tile
            // sits in its own transparent Material: the panel shell
            // paints a DecoratedBox background, and a ListTile over
            // a coloured DecoratedBox loses its ink (Flutter asserts
            // on exactly that) — the Material gives the tile its own
            // surface to paint on.
            Material(
              type: MaterialType.transparency,
              child: CheckboxListTile(
                value: audio.musicFadeIn,
                onChanged: audio.hasMusic
                    ? (v) => _state.setMusicFadeIn(v ?? false)
                    : null,
                title: const Text('Fade music in (1 second)'),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
            ),
            Material(
              type: MaterialType.transparency,
              child: CheckboxListTile(
                value: audio.musicFadeOut,
                onChanged: audio.hasMusic
                    ? (v) => _state.setMusicFadeOut(v ?? false)
                    : null,
                title: const Text('Fade music out (1 second)'),
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                dense: true,
              ),
            ),
            // Ducking: the music dips by itself while the clips'
            // own sound plays. A strength choice, not a slider —
            // Weak / Medium / Strong are the three honest settings
            // (Premiere's and Filmora's labelling, over the
            // sidechain build). Greyed out with no music, like
            // every music control in this panel.
            const SizedBox(height: 12),
            const Text(
              'Ducking',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            const Text(
              'On = the music dips by itself while the video\u2019s '
              'own sound plays, and comes back up when it stops.',
            ),
            const SizedBox(height: 8),
            SegmentedButton<DuckingStrength>(
              segments: [
                for (final strength in DuckingStrength.values)
                  ButtonSegment(
                    value: strength,
                    label: Text(strength.label),
                  ),
              ],
              selected: {audio.ducking},
              onSelectionChanged: audio.hasMusic
                  ? (s) => _state.setDucking(s.first)
                  : null,
            ),
            // With the video sound off there is nothing for the
            // music to dip under — say so instead of letting the
            // user wonder why nothing changed.
            if (audio.ducking != DuckingStrength.off &&
                audio.originalMuted) ...[
              const SizedBox(height: 4),
              const Text(
                'Video sound is off, so there is nothing for the '
                'music to dip under.',
              ),
            ],
            // The volume envelope: the user's points on the music.
            // Each stored point lists as a row (time — level, with
            // a delete button); below, two sliders compose the
            // next point and "Add point" stores it. The points
            // REPLACE the flat Music volume in the export (the
            // explanation says so); with none, the slider rules.
            const SizedBox(height: 12),
            const Text(
              'Volume envelope',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            const Text(
              'Set the music\u2019s loudness moment by moment. '
              'Between two points the level travels by the first '
              'point\u2019s curve \u2014 tap a point\u2019s curve name '
              'to change how it moves. '
              'With points set, they rule \u2014 the Music volume '
              'slider above no longer applies.',
            ),
            // One-tap shapes: ready-made point sets over the whole
            // video (fades, a dip, a swell) for anyone who does not
            // want to place points by hand. One tap replaces the
            // envelope (one undo step); the points it places are
            // ordinary points afterwards. Greyed out with no music
            // or no timeline, like every music control here.
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final preset in EnvelopePreset.values)
                  ActionChip(
                    label: Text(preset.label),
                    onPressed: audio.hasMusic &&
                            _state.project.totalDuration > Duration.zero
                        ? () => _state.applyEnvelopePreset(preset)
                        : null,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'One tap sets the points \u2014 you can still move '
              'every point yourself.',
            ),
            // The stored points, in time order (the state keeps
            // them sorted; a point added at an existing time
            // replaces that point).
            for (var i = 0; i < audio.envelope.length; i++)
              Row(
                children: [
                  // A pin marks the row as an envelope point.
                  const Icon(Icons.push_pin, size: 18),
                  const SizedBox(width: 8),
                  // The point's moment and level, in plain words.
                  Expanded(
                    child: Text(
                      '${formatDuration(audio.envelope[i].at)} \u2014 '
                      '${(audio.envelope[i].level * 100).round()}%',
                    ),
                  ),
                  // The point's curve: the shape of the segment
                  // FROM this point to the next one. The button
                  // names the current shape; tapping cycles to the
                  // next (Linear \u2192 Smooth \u2192 Fast \u2192
                  // Slow \u2192 Hold \u2192 Linear), one undo step
                  // per tap. On the last point it shapes nothing —
                  // the level simply holds after it — but the
                  // choice is stored like any other.
                  TextButton(
                    onPressed: audio.hasMusic
                        ? () => _state.setEnvelopePointCurve(
                              i,
                              audio.envelope[i].curve.next,
                            )
                        : null,
                    child: Text(audio.envelope[i].curve.label),
                  ),
                  // Delete: this point goes away; the line between
                  // its neighbours straightens out.
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Remove point',
                    onPressed: audio.hasMusic
                        ? () => _state.removeEnvelopePoint(i)
                        : null,
                  ),
                ],
              ),
            const SizedBox(height: 4),
            // The point composer: a Time slider over the video's
            // length and a Level slider, then the Add button.
            Row(
              children: [
                // The control's name, fixed width so rows line up.
                const SizedBox(width: 92, child: Text('Point time')),
                // The slider itself, taking the middle of the row.
                Expanded(
                  child: Slider(
                    value: _envTime.clamp(
                      0,
                      _envelopeMaxSeconds,
                    ),
                    min: 0,
                    max: _envelopeMaxSeconds,
                    onChanged: audio.hasMusic
                        ? (v) => setState(() => _envTime = v)
                        : null,
                  ),
                ),
                // The composed time, fixed width.
                SizedBox(
                  width: 44,
                  child: Text(
                    formatDuration(
                      Duration(
                        milliseconds: (_envTime * 1000).round(),
                      ),
                    ),
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ),
            Row(
              children: [
                // The control's name, fixed width so rows line up.
                const SizedBox(width: 92, child: Text('Point level')),
                // The slider itself, taking the middle of the row.
                Expanded(
                  child: Slider(
                    value: _envLevel.clamp(0.0, 1.0),
                    min: 0,
                    max: 1,
                    divisions: 100,
                    onChanged: audio.hasMusic
                        ? (v) => setState(() => _envLevel = v)
                        : null,
                  ),
                ),
                // The composed level as a percentage, fixed width.
                SizedBox(
                  width: 44,
                  child: Text(
                    '${(_envLevel * 100).round()}%',
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ),
            // Add: the composed point lands in the project (one
            // undo step). Needs music AND a timeline to place it
            // on — with no clips there is no moment to point at.
            OutlinedButton.icon(
              onPressed: audio.hasMusic &&
                      _state.project.totalDuration > Duration.zero
                  ? () => _state.addEnvelopePoint(
                        Duration(
                          milliseconds: (_envTime * 1000).round(),
                        ),
                        _envLevel,
                      )
                  : null,
              icon: const Icon(Icons.add),
              label: const Text('Add point'),
            ),
            // Voice Fix: the selected clip's own sound toolbox.
            // Like Cut Silences below it (and unlike everything
            // above it, which is about the project's music), this
            // section works on the SELECTED clip: a noise gate, a
            // compressor, a 3-band EQ and a limiter, with named
            // presets whose numbers the controls themselves show.
            const SizedBox(height: 12),
            const Text(
              'Voice Fix',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            // The section's scope in one line: whose sound, and
            // where in the export it happens.
            const Text(
              'Fixes this clip\u2019s own sound, before the music '
              'is mixed in.',
            ),
            const SizedBox(height: 8),
            // The section's live part: the gate messages and the
            // controls for the selected clip's fix.
            _buildVoiceFixBody(),
            // Noise Fix: the two-step noise reduction, part of
            // the selected clip's Voice Fix (its stage sits in
            // the fix's own chain, after the gate and before the
            // compressor). Step 1 measures the clip's noise
            // floor; step 2 removes noise by an amount the user
            // chooses — the Audacity shape, with the measured
            // difference printed rather than promised.
            const SizedBox(height: 12),
            const Text(
              'Noise Fix',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            // The section's scope in plain words: what it takes
            // out, and the two steps it takes to do it honestly.
            const Text(
              'Takes the steady hiss and hum out of this '
              'clip\u2019s own sound, in two steps: first '
              'measure the noise, then choose how much to '
              'remove.',
            ),
            const SizedBox(height: 8),
            // The section's live part: the gate messages, the
            // Measure button, the measured floor line, the
            // Amount slider and the removed-noise preview.
            _buildNoiseFixBody(),
            // Cut Silences: the honest silence detector. Unlike
            // everything above it in this panel (which is about
            // the project's music), this section works on the
            // SELECTED clip's own sound: a scan lists the clip's
            // silences, the user ticks the ones to remove, and
            // only then does anything change (the silent pieces
            // are ignored, never deleted — the Trim panel can
            // restore any of them).
            const SizedBox(height: 12),
            const Text(
              'Cut Silences',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            // The scope and the vocabulary, as small print — the
            // scan's honesty in one place: what it looks at, what
            // counts as a silence, and the promise that the scan
            // alone changes nothing.
            const Text(
              'Looks at the clip as trimmed, at plain speed. '
              'A silence is a stretch quieter than -35 dB lasting '
              'at least 0.5s. The scan only lists them — nothing '
              'is cut until you confirm.',
            ),
            const SizedBox(height: 8),
            // The section's live part: the gate messages, the
            // Find button, the found list and the outcome line.
            _buildCutSilencesBody(),
            // Perfect Cuts (wave 75): the review that reads
            // the SELECTED clip whole — its pauses (the scan
            // above, at a threshold the user picks), its
            // repeated lines and its unfinished tries (both
            // from the clip's captions) — and suggests the
            // cuts in one list, in its own sheet. Like every
            // auto feature here, it only proposes: nothing is
            // cut until the user checks the list and taps
            // Apply in the sheet, and the cuts land as
            // ignored pieces (one undo step), never deletes.
            const SizedBox(height: 12),
            const Text(
              'Perfect Cuts',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            // The scope in plain words: what it reads, what
            // it suggests, and the promise that the review
            // alone changes nothing.
            const Text(
              'Reviews the clip as trimmed, at plain speed: '
              'long pauses, lines said twice, and tries '
              'given up halfway (the last two are found from '
              'the clip\u2019s captions). The review only '
              'suggests — nothing is cut until you confirm '
              'the list.',
            ),
            const SizedBox(height: 8),
            // The section's live part: the gate messages,
            // the Review button that opens the sheet, and
            // the last outcome line.
            _buildPerfectCutsBody(),
            // Loud moments (wave 64): Cut Silences' mirror
            // image. Where that section hunts the QUIET
            // stretches, this one hunts the LOUD ones — the
            // Clipper skill's [LOUD +NdB] marks, as a scan:
            // the clip is measured second by second, the peaks
            // that stand well above the clip's own usual
            // loudness are listed as ~30-second moments, and
            // tapping one trims the clip to it. Like the scan
            // above it, this one only proposes — nothing is
            // trimmed until the user taps.
            const SizedBox(height: 12),
            const Text(
              'Loud moments',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            // The scope and the vocabulary, as small print —
            // the scan's honesty in one place: what it looks
            // at, what counts as a loud moment, and what a
            // tap does.
            const Text(
              'Looks at the clip as trimmed, at plain speed. '
              'A loud moment is a peak at least 6 dB louder '
              'than the clip\u2019s usual loudness, shown as '
              'about 30 seconds around the peak. Tap a moment '
              'to trim the clip to it.',
            ),
            const SizedBox(height: 8),
            // The section's live part: the gate messages, the
            // Find button, the found list and the outcome line.
            _buildLoudMomentsBody(),
            // Sound Fades (wave 60): the selected clip's own
            // sound rising from silence at its start and
            // settling back at its end, so the clip joins its
            // neighbours smoothly instead of its sound jumping.
            // Per-clip like Voice Fix above (the choices live
            // on the clip, beside its Voice Fix), with its own
            // chips row for each end.
            const SizedBox(height: 12),
            const Text(
              'Sound Fades',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            // The section's scope in one line: whose sound,
            // and what the fades do to it.
            const Text(
              'Fades this clip\u2019s own sound in at its start '
              'and out at its end, so it joins the clips '
              'around it smoothly.',
            ),
            const SizedBox(height: 8),
            // The section's live part: the gate lines and the
            // two chip rows for the selected clip.
            _buildSoundFadesBody(),
            // Sound effects (wave 70): the library of short
            // sounds — built-ins the app synthesises itself
            // (whooshes, pops, hits, chimes) plus the user's
            // own files — placed on the project at the
            // playhead. The Browse button opens the library
            // sheet; under it, the sounds already placed on
            // THIS project stand as a list, each removable.
            const SizedBox(height: 12),
            const Text(
              'Sound effects',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            // The section's scope in one line: what the
            // library holds and where an added sound lands.
            const Text(
              'Short sounds dropped onto the video at the '
              'playhead — a whoosh on a cut, a pop on a title. '
              'The built-ins are made by the app itself, from '
              'tones and noise.',
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const ValueKey<String>('audio-sfx-browse'),
              onPressed: _openSfxLibrary,
              icon: const Icon(Icons.library_music),
              label: const Text('Browse sound effects'),
            ),
            const SizedBox(height: 8),
            // Auto-place (wave 76): the review that reads
            // the whole project — its cuts, its captions,
            // its loud moments — and suggests sounds for
            // the moments that earn them, placed only on
            // the user's Apply, all in one undo step. It
            // needs a timeline to read: with no clip
            // standing, a plain line says so instead of a
            // button that would open an empty review.
            if (_state.project.clips.any((clip) => !clip.ignored))
              OutlinedButton.icon(
                key: const ValueKey<String>('audio-auto-sfx-open'),
                onPressed: _openAutoSfx,
                icon: const Icon(Icons.auto_awesome),
                label: const Text('Auto-place sounds'),
              )
            else
              const Text(
                'Add a clip first — auto-placement reads '
                'your timeline to suggest sounds.',
              ),
            // The last placement's outcome line, when one
            // has landed.
            if (_autoSfxMessage.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(_autoSfxMessage),
            ],
            // The section's live part: the placed list.
            _buildSfxBody(),
          ],
        ),
      ),
    );
  }

  // The Sound effects section's live part: the sounds placed
  // on this project, in the order they will be heard — each
  // with its moment and a Remove button (one undo step, like
  // its adding). Nothing placed: one quiet line says so, so
  // the section never reads as broken.
  Widget _buildSfxBody() {
    // The placements as they stand.
    final sounds = _state.project.sounds;
    if (sounds.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: 8),
        child: Text('No sound effects placed yet.'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        for (final sound in sounds)
          Row(
            children: [
              // A note marks the placed sound.
              const Icon(Icons.music_note, size: 18),
              const SizedBox(width: 8),
              // The sound's name and its moment.
              Expanded(
                child: Text(
                  '${sound.name} · at ${formatClock(sound.at)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              // Remove: the placement leaves (one undo step);
              // its file copy stays in the placed folder,
              // harmless, so Undo can bring the sound back.
              TextButton(
                key: ValueKey<String>('audio-sfx-remove-${sound.id}'),
                onPressed: () => _state.removeSound(sound.id),
                child: const Text('Remove'),
              ),
            ],
          ),
      ],
    );
  }

  // The Voice Fix section's live part (see the section header in
  // the Audio panel): why it cannot run when it cannot (no
  // selection / a clip with no sound — each in plain words), then
  // the preset chips and the four stages' controls for the
  // selected clip. Every control writes through
  // EditorState.setAudioFix with a copyWith of the clip's current
  // fix, so one control changes exactly its own field; the
  // sliders move the local mirrors while dragging and land on
  // onChangeEnd (one undo step per drag).
  Widget _buildVoiceFixBody() {
    // The clip the fix would belong to.
    final selected = _state.selectedClip;
    // No selection: say so instead of showing dead controls.
    if (selected == null) {
      return const Text('Select a clip on the timeline first.');
    }
    // A clip with no audio track has no sound to fix.
    if (!selected.hasAudio) {
      return const Text('This clip has no sound to fix.');
    }
    // The clip's stored fix: the controls' source of truth.
    final fix = selected.audioFix;
    // Applies one changed fix to this clip (one undo step).
    void apply(AudioFix next) => _state.setAudioFix(selected.id, next);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Which clip the fix belongs to.
        Text(
          'Selected clip: ${selected.fileName}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 8),
        // The preset chips: tapping one fills every control
        // below with that preset's numbers. The chip whose
        // numbers equal the current fix shows selected; once a
        // control is moved by hand, no chip matches and none
        // shows selected — the honest picture of a custom fix.
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (label, preset) in _voiceFixPresets)
              ChoiceChip(
                label: Text(label),
                selected: fix == preset,
                onSelected: (_) => apply(preset),
              ),
          ],
        ),
        const SizedBox(height: 8),
        // The gate: on/off, then its level slider (live only
        // while the gate is on — a sleeping stage's slider must
        // not pretend to apply).
        Row(
          children: [
            // The stage's name, taking the row's left side.
            const Expanded(child: Text('Noise gate')),
            // Flipping it stores the change at once.
            Switch(
              value: fix.gateOn,
              onChanged: (on) => apply(fix.copyWith(gateOn: on)),
            ),
          ],
        ),
        // What the gate does, in plain words.
        const Text(
          'Hushes the quiet gaps between words, so the hiss '
          'under them fades.',
        ),
        _voiceFixSlider(
          label: 'Gate level',
          value: _fixGateDb,
          min: AudioFix.gateMinDb,
          max: AudioFix.gateMaxDb,
          divisions: 40,
          enabled: fix.gateOn,
          format: (v) => '${v.round()} dB',
          onChanged: (v) => setState(() => _fixGateDb = v),
          onChangeEnd: (v) => apply(fix.copyWith(gateThresholdDb: v)),
        ),
        const SizedBox(height: 4),
        // The compressor: on/off, then its strength slider.
        Row(
          children: [
            // The stage's name, taking the row's left side.
            const Expanded(child: Text('Compressor')),
            // Flipping it stores the change at once.
            Switch(
              value: fix.compOn,
              onChanged: (on) => apply(fix.copyWith(compOn: on)),
            ),
          ],
        ),
        // What the compressor does, in plain words — including
        // its fixed recipe's shape (the numbers are on the model).
        const Text(
          'Steadies the voice: loud parts come down toward the '
          'quiet ones, then the whole thing lifts a little.',
        ),
        _voiceFixSlider(
          label: 'Strength',
          value: _fixRatio,
          min: AudioFix.ratioMin,
          max: AudioFix.ratioMax,
          divisions: 17,
          enabled: fix.compOn,
          format: (v) =>
              v == v.roundToDouble() ? '${v.round()} to 1' : '$v to 1',
          onChanged: (v) => setState(() => _fixRatio = v),
          onChangeEnd: (v) => apply(fix.copyWith(compRatio: v)),
        ),
        const SizedBox(height: 4),
        // The EQ: three always-live sliders (a band at 0 simply
        // does nothing), with the bands named in plain words.
        const Text(
          'Tone: Low is the bass, Mid is the body of the voice, '
          'High is the brightness.',
        ),
        _voiceFixSlider(
          label: 'Low',
          value: _fixEqLow,
          min: AudioFix.eqMinDb,
          max: AudioFix.eqMaxDb,
          divisions: 24,
          enabled: true,
          format: _eqText,
          onChanged: (v) => setState(() => _fixEqLow = v),
          onChangeEnd: (v) => apply(fix.copyWith(eqLow: v)),
        ),
        _voiceFixSlider(
          label: 'Mid',
          value: _fixEqMid,
          min: AudioFix.eqMinDb,
          max: AudioFix.eqMaxDb,
          divisions: 24,
          enabled: true,
          format: _eqText,
          onChanged: (v) => setState(() => _fixEqMid = v),
          onChangeEnd: (v) => apply(fix.copyWith(eqMid: v)),
        ),
        _voiceFixSlider(
          label: 'High',
          value: _fixEqHigh,
          min: AudioFix.eqMinDb,
          max: AudioFix.eqMaxDb,
          divisions: 24,
          enabled: true,
          format: _eqText,
          onChanged: (v) => setState(() => _fixEqHigh = v),
          onChangeEnd: (v) => apply(fix.copyWith(eqHigh: v)),
        ),
        const SizedBox(height: 4),
        // The limiter: the ceiling stage, on/off only (its -1 dB
        // is fixed — a ceiling you can move is not a ceiling).
        Row(
          children: [
            // The stage's name, taking the row's left side.
            const Expanded(child: Text('Limiter')),
            // Flipping it stores the change at once.
            Switch(
              value: fix.limiterOn,
              onChanged: (on) => apply(fix.copyWith(limiterOn: on)),
            ),
          ],
        ),
        // What the limiter does, in plain words.
        const Text(
          'Caps the loudest peaks at −1 dB — the ceiling the '
          'posting sites expect. It only ever turns peaks down.',
        ),
      ],
    );
  }

  // The Noise Fix section's live part (see the section header
  // in the Audio panel): why it cannot run when it cannot (no
  // selection / an ignored clip / a clip with no sound — each in
  // plain words, the Cut Silences gates), then step 1 (the
  // Measure button and the measured floor line), step 2 (the
  // Amount slider), and the "Hear what's removed" preview. The
  // floor and the dose live on the clip's fix — this body only
  // reads them and writes through EditorState.setAudioFix, one
  // undo step per commit, exactly like the Voice Fix body.
  Widget _buildNoiseFixBody() {
    // The clip the fix would belong to.
    final selected = _state.selectedClip;
    // No selection: say so instead of showing dead controls.
    if (selected == null) {
      return const Text('Select a clip on the timeline first.');
    }
    // The clip's stored fix: the controls' source of truth.
    final fix = selected.audioFix;
    // Applies one changed fix to this clip (one undo step).
    void apply(AudioFix next) => _state.setAudioFix(selected.id, next);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Which clip the fix belongs to.
        Text(
          'Selected clip: ${selected.fileName}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        // The gates, in the order a user would meet them: an
        // ignored clip is out of the export already, and a
        // silent clip has no noise to measure.
        if (selected.ignored)
          const Text(
            'This clip is ignored — restore it in the Trim '
            'panel before fixing its noise.',
          )
        else if (!selected.hasAudio)
          // The section's own verb, like Cut Silences' "no
          // sound to check" beside Voice Fix's "no sound to
          // fix": one clip, one answer per section.
          const Text('This clip has no sound to measure.')
        else ...[
          const SizedBox(height: 4),
          // Step 1: measure the noise (disabled while a
          // measurement is running).
          OutlinedButton.icon(
            onPressed: _measuringNoise ? null : _measureNoise,
            icon: const Icon(Icons.hearing),
            label: const Text('Measure the noise'),
          ),
          // While the measurement runs: a small spinner and
          // its word (the Cut Silences busy row's shape).
          if (_measuringNoise) ...[
            const SizedBox(height: 8),
            const Row(
              children: [
                // The busy wheel, sized to sit beside text.
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 8),
                Text('Measuring the noise…'),
              ],
            ),
          ],
          // The measured floor, once step 1 has been done: the
          // number itself, and what it is a number OF — the
          // stored measurement, rounded for print only.
          if (fix.noiseFloorDb != null) ...[
            const SizedBox(height: 8),
            Text(
              'Noise floor: '
              '${'${fix.noiseFloorDb!.round()}'.replaceAll('-', '−')} '
              'dB (the quietest half-second of this clip)',
            ),
          ],
          const SizedBox(height: 8),
          // Step 2: how much noise to take out. The slider
          // moves the local mirror while dragging and lands on
          // onChangeEnd (one undo step per drag) — the Voice
          // Fix sliders' own widget, so the drag protection is
          // the shared _fixDragging flag.
          _voiceFixSlider(
            label: 'Amount',
            value: _fixNoiseAmount,
            min: AudioFix.noiseAmountMin.toDouble(),
            max: AudioFix.noiseAmountMax.toDouble(),
            divisions: 100,
            enabled: true,
            format: (v) => '${v.round()}%',
            onChanged: (v) => setState(() => _fixNoiseAmount = v),
            onChangeEnd: (v) =>
                apply(fix.copyWith(noiseAmount: v.round())),
          ),
          // What the dose means, in plain words.
          const Text(
            'How much of the steady noise to take out. At 0 '
            'the fix is off.',
          ),
          // The tip, while step 1 has not been done: the fix
          // still works unmeasured, and the panel says plainly
          // that it works less well (measured, not marketing:
          // the same reduction on a -35 dB hiss removed about
          // 11.5 dB with the measured floor, about 0.3 dB
          // without it).
          if (fix.noiseFloorDb == null) ...[
            const SizedBox(height: 4),
            const Text(
              'Tip: Measure the noise first — the fix works '
              'better when it knows your noise.',
            ),
          ],
          const SizedBox(height: 8),
          // The preview: a few seconds of ONLY the removed
          // noise, handed to the share sheet to be heard.
          OutlinedButton.icon(
            onPressed:
                _renderingRemovedNoise ? null : _hearRemovedNoise,
            icon: const Icon(Icons.headphones),
            label: const Text('Hear what\u2019s removed'),
          ),
          // While the preview renders: the busy row again.
          if (_renderingRemovedNoise) ...[
            const SizedBox(height: 8),
            const Row(
              children: [
                // The busy wheel, sized to sit beside text.
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 8),
                Text('Making the removed-noise clip…'),
              ],
            ),
          ],
        ],
        // The last outcome line, when there is one (the dose
        // gate's answer, the made preview's report).
        if (_noiseMessage.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(_noiseMessage),
        ],
      ],
    );
  }

  // An EQ gain as the slider rows print it: a signed whole dB
  // ("+2 dB", "−2 dB", "0 dB").
  String _eqText(double v) {
    // The gain rounded to the whole dB the slider steps in.
    final rounded = v.round();
    return rounded > 0 ? '+$rounded dB' : '$rounded dB';
  }

  // One Voice Fix slider row: the name, the slider, and the live
  // value — the _filterSlider shape, kept separate because its
  // drag flag and its enabled switch are the fix's own: a stage's
  // slider sleeps while its stage is off, so a greyed control
  // never pretends to apply.
  Widget _voiceFixSlider({
    required String label,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required bool enabled,
    required ValueChanged<double> onChanged,
    required ValueChanged<double> onChangeEnd,
    String Function(double)? format,
  }) {
    return Row(
      children: [
        // The control's name, fixed width so the rows line up.
        SizedBox(width: 92, child: Text(label)),
        // The slider itself, taking the middle of the row.
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChangeStart: enabled ? (_) => _fixDragging = true : null,
            onChanged: enabled ? onChanged : null,
            onChangeEnd: enabled
                ? (v) {
                    // The drag is over BEFORE the value lands in
                    // the state, so the sync that follows may
                    // mirror it back safely.
                    _fixDragging = false;
                    onChangeEnd(v);
                  }
                : null,
          ),
        ),
        // The live value, formatted, fixed width.
        SizedBox(
          width: 44,
          child: Text(
            format?.call(value) ?? value.toStringAsFixed(2),
            textAlign: TextAlign.right,
          ),
        ),
      ],
    );
  }

  // The Cut Silences section's live part (see the section header in
  // the Audio panel): which clip it works on, why it cannot run
  // when it cannot (no selection / an ignored clip / no sound / a
  // sped-up clip / a frozen ending — each in plain words), the
  // Find button, the found list with its tick boxes and the two
  // action buttons, and the last outcome line.
  Widget _buildCutSilencesBody() {
    // The clip the section would work on.
    final selected = _state.selectedClip;
    // No selection (possible when the last clip was just deleted):
    // say so instead of showing a dead button.
    if (selected == null) {
      return const Text('Select a clip on the timeline first.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Which clip the scan and the cut belong to.
        Text(
          'Selected clip: ${selected.fileName}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        // The gates, in the order a user would meet them: an
        // ignored clip is out of the export already, a silent
        // clip has nothing to hear, and a sped-up clip is refused
        // outright — the scan's ranges are source-time positions,
        // and v1 maps them only at plain 1x speed, so the honest
        // answer is to ask for plain speed instead of cutting at
        // wrong moments.
        if (selected.ignored)
          const Text(
            'This clip is ignored — restore it in the Trim panel '
            'before checking its silences.',
          )
        else if (!selected.hasAudio)
          const Text('This clip has no sound to check.')
        else if (selected.speed != 1.0 ||
            selected.speedCurve != SpeedCurve.none)
          const Text('Set the clip to plain 1x speed first')
        // A frozen ending is refused too (wave 55): the scan
        // hears the moving window, and the freeze is a still
        // picture after it — take the freeze off in the Trim
        // panel first (EditorState.cutSilences backstops this).
        else if (selected.freezeDuration > Duration.zero)
          const Text(
            'This clip\u2019s ending is frozen — take the '
            'freeze off in the Trim panel before checking '
            'its silences.',
          )
        else ...[
          // Find: run the scan (disabled while one is running).
          OutlinedButton.icon(
            onPressed: _findingSilences ? null : _findSilences,
            icon: const Icon(Icons.hearing),
            label: const Text('Find silences'),
          ),
          // While the scan runs: a small spinner and its word.
          if (_findingSilences) ...[
            const SizedBox(height: 8),
            const Row(
              children: [
                // The busy wheel, sized to sit beside text.
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 8),
                Text('Listening to the clip…'),
              ],
            ),
          ],
          // The found list, when a scan answered for THIS clip in
          // THIS trim window (a re-trim retires the list — see
          // _silenceKeyFor).
          if (_foundSilences != null &&
              _foundSilencesKey == _silenceKeyFor(selected))
            ..._buildSilenceList(_foundSilences!),
        ],
        // The last outcome line, when there is one (an empty
        // scan, a finished cut, a nothing-ticked tap).
        if (_silenceMessage.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(_silenceMessage),
        ],
      ],
    );
  }

  // The found-silences list: the count line, one tick-box row per
  // silence (all ticked when the scan lands — the user unticks
  // what they want to KEEP), and the Cut / Clear buttons. The rows
  // sit in transparent Material for the same reason the fade tiles
  // do: a CheckboxListTile over the panel's DecoratedBox loses its
  // ink without one.
  List<Widget> _buildSilenceList(List<SilenceRange> ranges) {
    // The silences' combined length, for the count line.
    final total = ranges.fold(
      Duration.zero,
      (sum, range) => sum + range.length,
    );
    return [
      const SizedBox(height: 8),
      // The count line: how many, and how much time they take.
      Text(
        'Found ${ranges.length} silence${ranges.length == 1 ? '' : 's'}'
        ' · ${(total.inMilliseconds / 1000).toStringAsFixed(1)} '
        'seconds total',
      ),
      // One row per silence: its span as clock positions inside
      // the clip, its length, and its tick box.
      for (var i = 0; i < ranges.length; i++)
        Material(
          type: MaterialType.transparency,
          child: CheckboxListTile(
            value: _tickedSilences.contains(i),
            onChanged: (ticked) => setState(() {
              // Tick or untick this row (a null answer counts as
              // unticked — the tile is two-state here).
              if (ticked ?? false) {
                _tickedSilences.add(i);
              } else {
                _tickedSilences.remove(i);
              }
            }),
            title: Text(
              '${formatClock(ranges[i].start)} – '
              '${formatClock(ranges[i].end)} · '
              '${(ranges[i].length.inMilliseconds / 1000).toStringAsFixed(1)}s',
            ),
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            dense: true,
          ),
        ),
      // The two actions: cut what is ticked (one undo step, in
      // the state), or clear the list and leave the clip alone.
      Row(
        children: [
          // Cut: the one consequential button — filled, so it
          // reads as the action the whole list exists for.
          FilledButton(
            onPressed: _cutTickedSilences,
            child: const Text('Cut the ticked ones'),
          ),
          const SizedBox(width: 8),
          // Clear: retire the list without changing the clip.
          TextButton(
            onPressed: () => setState(() {
              _foundSilences = null;
              _foundSilencesKey = '';
              _tickedSilences = {};
              _silenceMessage = '';
            }),
            child: const Text('Clear list'),
          ),
        ],
      ),
    ];
  }

  // The Perfect Cuts section's live part (see the section
  // header in the Audio panel): which clip it works on, why
  // it cannot run when it cannot (the Cut Silences gates,
  // worded for this section, plus the backwards gate the
  // Auto Captions sheet keeps — the review's word evidence
  // assumes speech running forwards), the Review button
  // that opens the sheet, and the last outcome line.
  Widget _buildPerfectCutsBody() {
    // The clip the section would work on.
    final selected = _state.selectedClip;
    // No selection: say so instead of showing a dead button.
    if (selected == null) {
      return const Text('Select a clip on the timeline first.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Which clip the review belongs to.
        Text(
          'Selected clip: ${selected.fileName}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        // The gates, in the order a user would meet them —
        // the Cut Silences family, for the same reasons:
        // an ignored clip is out of the export already, a
        // silent clip has nothing to hear, a backwards
        // clip's speech runs the wrong way for the word
        // checks, a sped-up clip is refused because the
        // review's ranges are source-time positions mapped
        // only at plain 1x speed, and a frozen ending
        // stands outside the window the review reads
        // (EditorState.applyPerfectCuts backstops it).
        if (selected.ignored)
          const Text(
            'This clip is ignored — restore it in the Trim panel '
            'before reviewing it.',
          )
        else if (!selected.hasAudio)
          const Text('This clip has no sound to review.')
        else if (selected.reversed)
          const Text(
            'This clip plays backwards — turn Play backwards '
            'off in the Trim panel before reviewing it.',
          )
        else if (selected.speed != 1.0 ||
            selected.speedCurve != SpeedCurve.none)
          // Worded for this section, like Loud Moments'
          // gates: the panel's sections never share a
          // gate line, so each refusal names its own door.
          const Text('Set the clip to plain 1x speed to review it.')
        else if (selected.freezeDuration > Duration.zero)
          const Text(
            'This clip\u2019s ending is frozen — take the '
            'freeze off in the Trim panel before reviewing '
            'it.',
          )
        else
          // Review: open the sheet (the review itself —
          // scan, list, ticks, Apply — lives there).
          OutlinedButton.icon(
            key: const ValueKey<String>('perfect-cuts-open'),
            onPressed: _openPerfectCuts,
            icon: const Icon(Icons.auto_fix_high),
            label: const Text('Review this clip'),
          ),
        // The last outcome line, when an apply has landed.
        if (_perfectCutsMessage.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(_perfectCutsMessage),
        ],
      ],
    );
  }

  // The Loud moments section's live part (see the section
  // header in the Audio panel): which clip it works on, why it
  // cannot run when it cannot (no selection / an ignored clip
  // / no sound / a sped-up clip / a frozen ending — each in
  // plain words, worded for THIS section so its lines never
  // collide with Cut Silences' own), the Find button, the
  // found list and the last outcome line.
  Widget _buildLoudMomentsBody() {
    // The clip the section would work on.
    final selected = _state.selectedClip;
    // No selection (possible when the last clip was just
    // deleted): say so instead of showing a dead button.
    if (selected == null) {
      return const Text('Select a clip on the timeline first.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Which clip the scan and the trim belong to.
        Text(
          'Selected clip: ${selected.fileName}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),
        // The gates, in the order a user would meet them — the
        // Cut Silences gates, for the same reasons: an ignored
        // clip is out of the export already, a silent clip has
        // nothing to hear, and the scan's moments are
        // source-time positions the panel maps only at plain
        // 1x speed with no frozen ending standing after the
        // window (EditorState.setTrim stays the only road in).
        if (selected.ignored)
          const Text(
            'This clip is ignored — restore it in the Trim panel '
            'before checking its loud moments.',
          )
        else if (!selected.hasAudio)
          const Text('This clip has no sound to check for loud moments.')
        else if (selected.speed != 1.0 ||
            selected.speedCurve != SpeedCurve.none)
          const Text('Set the clip to plain 1x speed to find its '
              'loud moments.')
        else if (selected.freezeDuration > Duration.zero)
          const Text(
            'This clip\u2019s ending is frozen — take the '
            'freeze off in the Trim panel before checking '
            'its loud moments.',
          )
        else ...[
          // Find: run the scan (disabled while one is running).
          OutlinedButton.icon(
            onPressed: _findingMoments ? null : _findLoudMoments,
            icon: const Icon(Icons.volume_up),
            label: const Text('Find loud moments'),
          ),
          // While the scan runs: a small spinner and its word.
          if (_findingMoments) ...[
            const SizedBox(height: 8),
            const Row(
              children: [
                // The busy wheel, sized to sit beside text.
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 8),
                Text('Listening for loud moments…'),
              ],
            ),
          ],
          // The found list, when a scan answered for THIS clip
          // in THIS trim window (a re-trim or a clip switch
          // retires the list — see _momentKeyFor).
          if (_foundMoments != null &&
              _foundMomentsKey == _momentKeyFor(selected))
            ..._buildLoudMomentList(_foundMoments!),
        ],
        // The last outcome line, when there is one (an empty
        // scan, a finished trim).
        if (_momentMessage.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(_momentMessage),
        ],
      ],
    );
  }

  // The found-moments list: the count line and one tappable
  // row per moment — its start as a clock position inside the
  // clip, its length, and how far its peak stands above the
  // clip's usual loudness. Tapping a row trims the clip to
  // that moment (one undo step, in the state). The rows sit in
  // transparent Material for the same reason the silence rows
  // do: a ListTile over the panel's DecoratedBox loses its ink
  // without one.
  List<Widget> _buildLoudMomentList(List<LoudMoment> moments) {
    return [
      const SizedBox(height: 8),
      // The count line: how many moments the scan found.
      Text(
        'Found ${moments.length} loud moment'
        '${moments.length == 1 ? '' : 's'}',
      ),
      // One row per moment, strongest first (the picker's
      // order): start, length and the peak's height.
      for (final moment in moments)
        Material(
          type: MaterialType.transparency,
          child: ListTile(
            // The tap IS the feature: trim the clip to this
            // moment (see _applyLoudMoment).
            onTap: () => _applyLoudMoment(moment),
            title: Text(
              '${formatClock(moment.start)} · '
              '${(moment.length.inMilliseconds / 1000).toStringAsFixed(1)}s'
              ' · +${moment.louderDb.round()} dB louder than usual',
            ),
            // The scissors cue: this row cuts the clip down
            // to the moment it names.
            trailing: const Icon(Icons.content_cut),
            contentPadding: EdgeInsets.zero,
            dense: true,
          ),
        ),
    ];
  }

  // The Sound Fades section's live part (see the section
  // header in the Audio panel): why it cannot run when it
  // cannot (no selection / a clip with no sound — each in
  // plain words, the Voice Fix body's habit), then the two
  // chip rows for the selected clip — one for the fade in,
  // one for the fade out. Every tap writes through
  // EditorState.setClipFadeIn / setClipFadeOut, one undo
  // step per tap.
  Widget _buildSoundFadesBody() {
    // The clip the fades would belong to.
    final selected = _state.selectedClip;
    // No selection: say so instead of showing dead controls.
    if (selected == null) {
      return const Text('Select a clip on the timeline first.');
    }
    // A clip with no audio track has no sound to fade (the
    // stored choice would be moot — its export track is
    // generated silence, which needs no fading).
    if (!selected.hasAudio) {
      return const Text('This clip has no sound to fade.');
    }
    // One end's chip row: the offered lengths
    // (Clip.fadeChoices), the stored one selected. The keys
    // carry the end and the length in milliseconds, so a
    // test can address every chip exactly (the half-second
    // choice would collide with None in whole seconds).
    Widget fadeRow({
      required String end,
      required Duration current,
      required void Function(Duration) onPick,
    }) {
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final choice in Clip.fadeChoices)
            ChoiceChip(
              // A key so tests can address each chip.
              key: ValueKey<String>(
                'audio-fade-$end-${choice.inMilliseconds}',
              ),
              label: Text(
                choice == Duration.zero
                    ? 'None'
                    : choice.inMilliseconds == 500
                        ? '0.5s'
                        : '${choice.inSeconds}s',
              ),
              selected: current == choice,
              onSelected: (_) => onPick(choice),
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Which clip the fades belong to.
        Text(
          'Selected clip: ${selected.fileName}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 8),
        // The fade in: the sound rises from silence over
        // this long at the clip's start.
        const Text(
          'Sound fades in',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        const Text(
          'The sound rises from quiet over this long at '
          'the clip\u2019s start.',
          style: TextStyle(fontSize: 12),
        ),
        const SizedBox(height: 8),
        fadeRow(
          end: 'in',
          current: selected.fadeInDuration,
          onPick: (choice) =>
              _state.setClipFadeIn(selected.id, choice),
        ),
        const SizedBox(height: 12),
        // The fade out: the sound settles back to silence
        // over this long at the clip's end — before any
        // freeze hold, which is silence already.
        const Text(
          'Sound fades out',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        const Text(
          'The sound settles back to quiet over this long '
          'at the clip\u2019s end.',
          style: TextStyle(fontSize: 12),
        ),
        const SizedBox(height: 8),
        fadeRow(
          end: 'out',
          current: selected.fadeOutDuration,
          onPick: (choice) =>
              _state.setClipFadeOut(selected.id, choice),
        ),
      ],
    );
  }

  // The envelope composer's time-slider range: the video's length
  // in seconds, at least 1 so the slider always has a range (with
  // no clips the Add button stays disabled anyway).
  double get _envelopeMaxSeconds {
    // The video's length in fractional seconds.
    final seconds =
        _state.project.totalDuration.inMilliseconds / 1000;
    return seconds < 1 ? 1 : seconds;
  }

  // The Quality panel: the export resolution choice, plus the
  // loudness even-out switch. Since the switch joined, the panel
  // is tall enough to overflow a short screen, so — like Text,
  // Audio and Export — its content sits in a height-capped scroll
  // view and the page itself never scrolls.
  Widget _buildQualityPanel() {
    // The most height the panel content may take: the screen minus
    // the fixed chrome around it, with a floor so it never
    // vanishes (the same maths as the Text panel).
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('quality-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Quality'),
        // 720p (smaller file) or 1080p (sharper) — one tap applies.
        SegmentedButton<ExportQuality>(
          segments: const [
            ButtonSegment(value: ExportQuality.p720, label: Text('720p')),
            ButtonSegment(value: ExportQuality.p1080, label: Text('1080p')),
          ],
          selected: {_state.project.quality},
          onSelectionChanged: (s) => _state.setQuality(s.first),
        ),
        const SizedBox(height: 8),
        // What the two numbers mean, in plain words — nobody should
        // need to know what the "p" stands for to choose.
        const Text('720p makes a smaller file. 1080p is sharper.'),
        const SizedBox(height: 12),
        // Loudness even-out: an export-time finish, so its switch
        // lives with the export choices here in Quality, not in
        // the Audio panel (which shapes the music itself).
        Row(
          children: [
            // The control's name, taking the row's left side.
            const Expanded(child: Text('Even out loudness')),
            // Flipping it stores the choice at once.
            Switch(
              value: _state.project.evenOutLoudness,
              onChanged: (on) => _state.setEvenOutLoudness(on),
            ),
          ],
        ),
            // What it does, in plain words, with the honest promise:
            // one shared level for every video, the one the platforms
            // expect.
            const Text(
              'Makes quiet and loud videos the same level \u2014 best '
              'for posting.',
            ),
            const SizedBox(height: 16),
            // The sound check (wave 9): measure before you post.
            // The check renders the project's real export graph —
            // music, ducking and the even-out switch above exactly
            // as they stand — to a temporary WAV and reads its
            // levels, so the three lines describe the video the
            // user is about to export, not an estimate of it. The
            // check is information only: it never blocks the
            // export, and a failure shows as a plain message.
            const Text(
              'Sound check',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            // What is being measured, in one honest line.
            const Text(
              'Measures the sound of the video you are about to '
              'export.',
            ),
            const SizedBox(height: 8),
            // The button: disabled while a check or an export is
            // running, or with no clips to measure.
            OutlinedButton(
              onPressed: (_measuring ||
                      _exporting ||
                      _state.project.isEmpty)
                  ? null
                  : _checkSound,
              child: const Text('Check the sound'),
            ),
            // While a check runs: a small spinner and its words.
            if (_measuring) ...[
              const SizedBox(height: 8),
              const Row(
                children: [
                  // The spinner, kept small beside its words.
                  SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 8),
                  // What is happening, plainly.
                  Text('Measuring the sound\u2026'),
                ],
              ),
            ],
            // A finished check: the three lines, each value
            // beside its target with its verdict word.
            if (_measuredLevels != null) ...[
              const SizedBox(height: 8),
              for (final line in _measuredLevels!.lines) Text(line),
            ],
            // A check that could not run: the reason, plainly.
            if (_measureMessage.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(_measureMessage),
            ],
          ],
        ),
      ),
    );
  }

  // The Export panel: while exporting, a progress bar and percentage;
  // afterwards, the plain-words result box (green success / red real
  // error) and — once a video file exists — the big Share button and
  // the Post to TikTok button under it. Under those sits the Export
  // shelf (wave 14): the draft, GIF and audio-only renders, each with
  // its honest small print — the other ways the project leaves the
  // app, on the front shelf rather than hidden in a menu.
  // Wording and behaviour are exactly v1.1.0's; only the home changed.
  //
  // The content sits in a height-capped scroll view like the other
  // tall panels: the result text is the one unbounded-height content
  // in the editor (a full ffmpeg error runs to many lines), and on a
  // short screen it could push the fixed editor column past the
  // bottom — the small-screen tests' inspection caught that.
  Widget _buildExportPanel() {
    // The most height the panel content may take (the same maths as
    // the Text panel — see its comment for the breakdown).
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;
    // The shelf's buttons sleep while any render runs (their own
    // included) and when there is nothing to render yet.
    final shelfBusy = _exporting || _state.project.isEmpty;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('export-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Export'),
            // The File name field (wave 69): the name the main
            // export will be saved under, chosen by the user
            // instead of only ever the app's dated default. It
            // opens pre-filled — with the project's remembered
            // name when it has one, else with the name the app
            // would use now (the selected preset's pattern, or
            // the dated name) — and typing replaces it: the
            // words are remembered on the project at once, and
            // at export time they are cleaned (illegal
            // characters stripped) and uniquified against the
            // album. The ".mp4" is NOT part of the field: it
            // stands as the suffix, the format's own ending.
            const Text(
              'File name',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            TextField(
              // A key so tests can address this field directly.
              key: const ValueKey<String>('export-file-name'),
              controller: _exportNameController,
              // The name is settled before a render starts:
              // the field sleeps while one runs.
              enabled: !_exporting,
              decoration: const InputDecoration(
                hintText: 'Name this export',
                suffixText: '.mp4',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: _onExportNameChanged,
            ),
            const SizedBox(height: 12),
            // The panel's own Export button, under the field:
            // the same action as the header pill and the tool
            // line's Export tool — it renders the project and
            // saves it under the name above.
            SizedBox(
              width: double.infinity,
              height: 56,
              child: ElevatedButton.icon(
                // A key so tests can address this button.
                key: const ValueKey<String>('export-panel-export'),
                onPressed: _exporting || _state.project.isEmpty
                    ? null
                    : _export,
                icon: const Icon(Icons.movie_creation_outlined, size: 28),
                label: const Text(
                  'Export',
                  style: TextStyle(fontSize: 20),
                ),
              ),
            ),
            // While the render runs: bar + percentage.
            if (_exporting) ...[
              LinearProgressIndicator(value: _exportProgress),
              const SizedBox(height: 4),
              Text('Exporting… ${(_exportProgress * 100).round()}%'),
            ],
            // The result message, when there is one.
            if (_exportMessage.isNotEmpty) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _exportFailed
                      ? Colors.red.withValues(alpha: 0.15)
                      : Colors.green.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(_exportMessage),
              ),
            ],
            // After an export produced a file (whether the Gallery save
            // worked or not — see _export): send it straight out.
            if (_lastExportPath != null && !_exporting) ...[
              const SizedBox(height: 12),
              SizedBox(
                height: 56,
                child: ElevatedButton.icon(
                  onPressed: _shareLastExport,
                  icon: const Icon(Icons.share, size: 28),
                  label: const Text(
                    'Share video',
                    style: TextStyle(fontSize: 20),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              // Post to TikTok: the same exported file, handed
              // straight to the TikTok app's own posting screen (or
              // to the share sheet when no TikTok app is installed —
              // see _postToTikTok). The music-note icon is the
              // closest plain symbol for TikTok; the label says the
              // name outright.
              SizedBox(
                height: 56,
                child: ElevatedButton.icon(
                  // A key so tests can address this button directly.
                  key: const ValueKey<String>('post-to-tiktok'),
                  onPressed: _postToTikTok,
                  icon: const Icon(Icons.music_note, size: 28),
                  label: const Text(
                    'Post to TikTok',
                    style: TextStyle(fontSize: 20),
                  ),
                ),
              ),
              // Share captions: the export's .srt sidecar, when
              // the export carried captions (see _export — the
              // sidecar is written then, and only then). Same
              // share sheet, the subtitle file attached.
              if (_lastExportSrtPath != null) ...[
                const SizedBox(height: 12),
                SizedBox(
                  height: 56,
                  child: ElevatedButton.icon(
                    // A key so tests can address this button.
                    key: const ValueKey<String>('share-captions'),
                    onPressed: _shareCaptions,
                    icon: const Icon(Icons.subtitles_outlined, size: 28),
                    label: const Text(
                      'Share captions (.srt)',
                      style: TextStyle(fontSize: 20),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              // Post Generator (wave 74): the Post to TikTok
              // button's companion — a ready-to-post pack
              // (picture card, post words, hashtags) built
              // from this video's own title and captions,
              // edited and saved/shared from its sheet (see
              // _openPostGenerator). It stands whenever an
              // export does, captions or not: without
              // captions the pack works from the title alone
              // and says so.
              SizedBox(
                height: 56,
                child: ElevatedButton.icon(
                  // A key so tests can address this button.
                  key: const ValueKey<String>('post-generator-open'),
                  onPressed: _openPostGenerator,
                  icon: const Icon(Icons.post_add_outlined, size: 28),
                  label: const Text(
                    'Post Generator',
                    style: TextStyle(fontSize: 20),
                  ),
                ),
              ),
            ],
            // The Presets row (wave 27): named export presets —
            // the three built-ins first, then the user's own,
            // newest first. Tapping a chip selects it (tapping
            // the selected one again deselects); while one is
            // selected, the main Export button and the shelf
            // below render through its deltas and name the file
            // by its pattern. A long press on a USER preset chip
            // offers its delete (built-ins are data — they
            // cannot be deleted).
            const SizedBox(height: 16),
            const Divider(),
            const Text(
              'Presets',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final preset in [
                  ...ExportPreset.builtIns,
                  ..._userPresets,
                ])
                  if (preset.isBuiltIn)
                    // A built-in chip: tap selects / deselects.
                    ChoiceChip(
                      // A key so tests can address this chip.
                      key: ValueKey<String>(
                        'export-preset-${preset.id}',
                      ),
                      label: Text(preset.name),
                      selected: _selectedPreset?.id == preset.id,
                      onSelected: _exporting
                          ? null
                          : (_) => _togglePreset(preset),
                    )
                  else
                    // A user chip: the same tap, plus the
                    // long-press delete wrapped around it.
                    GestureDetector(
                      onLongPress: _exporting
                          ? null
                          : () => _deleteUserPreset(preset),
                      child: ChoiceChip(
                        // A key so tests can address this chip.
                        key: ValueKey<String>(
                          'export-preset-${preset.id}',
                        ),
                        label: Text(preset.name),
                        selected: _selectedPreset?.id == preset.id,
                        onSelected: _exporting
                            ? null
                            : (_) => _togglePreset(preset),
                      ),
                    ),
              ],
            ),
            const SizedBox(height: 4),
            // The delta promise, printed where the choice is
            // made: a preset touches this export only.
            const Text(
              'A preset changes only this export — your project '
              'keeps its own settings.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 8),
            // Save the panel's current choices (the project's
            // canvas, quality and even-out, as they stand) as a
            // new user preset.
            SizedBox(
              height: 48,
              child: OutlinedButton.icon(
                // A key so tests can address this button directly.
                key: const ValueKey<String>('save-export-preset'),
                onPressed: shelfBusy ? null : _saveCurrentAsPreset,
                icon: const Icon(Icons.bookmark_add_outlined, size: 22),
                label: const Text('Save current as preset'),
              ),
            ),
            // The Queue (wave 36): line up several exports —
            // the current selection, again and again in any
            // mix — then run them one by one. Each job renders
            // through the single export's own core with its
            // own preset and its own Gallery name; a job that
            // fails stays in the list wearing its real error
            // while the rest still run (see _exportAllQueued).
            const SizedBox(height: 16),
            const Divider(),
            const Text(
              'Queue',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            // Line up the CURRENT selection: the selected
            // preset, or the plain export when none is
            // selected. The button sleeps while a render runs,
            // on an empty project, and at the queue's cap.
            SizedBox(
              height: 48,
              child: OutlinedButton.icon(
                // A key so tests can address this button.
                key: const ValueKey<String>('queue-add'),
                onPressed: shelfBusy || _exportQueue.isFull
                    ? null
                    : _addCurrentExportToQueue,
                icon: const Icon(Icons.playlist_add, size: 22),
                label: const Text('Add this export to queue'),
              ),
            ),
            // The lined-up jobs, in run order: the job's label
            // and a ✕ that takes it out again. A failed job's
            // real error stands under its row, in red, until
            // the job succeeds or is removed. The rows freeze
            // while a run is working.
            for (final job in _exportQueue.jobs) ...[
              const SizedBox(height: 8),
              Row(
                // A key so tests can address this row.
                key: ValueKey<String>('queue-job-${job.id}'),
                children: [
                  const Icon(Icons.movie_outlined, size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Text(job.label)),
                  IconButton(
                    // A key so tests can address this ✕.
                    key: ValueKey<String>('queue-remove-${job.id}'),
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: _queueRunning
                        ? null
                        : () => _removeQueueJob(job),
                  ),
                ],
              ),
              if (_queueJobErrors[job.id] != null)
                Padding(
                  padding: const EdgeInsets.only(left: 28),
                  child: Text(
                    _queueJobErrors[job.id]!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Colors.red,
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 8),
            // Run the whole queue. Disabled with nothing lined
            // up — the count in the label says how many will
            // run.
            SizedBox(
              height: 48,
              child: ElevatedButton.icon(
                // A key so tests can address this button.
                key: const ValueKey<String>('queue-export-all'),
                onPressed: shelfBusy || _exportQueue.isEmpty
                    ? null
                    : _exportAllQueued,
                icon: const Icon(Icons.playlist_play, size: 22),
                label: Text('Export all (${_exportQueue.length})'),
              ),
            ),
            // While a run works: where it stands, in the
            // brief's own shape — the job's place in the run
            // and its label.
            if (_queueRunning) ...[
              const SizedBox(height: 8),
              Text(
                'Exporting ${_queueRunIndex + 1} of $_queueRunTotal '
                '— $_queueCurrentLabel…',
              ),
            ],
            const SizedBox(height: 4),
            // What a queue run promises, printed where the
            // queue is built.
            const Text(
              'Exports run one by one. Each is saved to your '
              'Gallery with its own name.',
              style: TextStyle(fontSize: 12),
            ),
            // The Export shelf (wave 14): the other ways this
            // project leaves the app, on the front shelf under the
            // main export — a fast half-size draft, an animated
            // GIF, and the sound on its own. Each button runs its
            // own render and reports in this same panel (progress
            // and the result box above), and each carries its
            // honest small print under it.
            const SizedBox(height: 16),
            const Divider(),
            const Text(
              'More ways to save',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            // Draft: half size, fastest settings — a check render,
            // not the final video.
            SizedBox(
              height: 48,
              child: OutlinedButton.icon(
                // A key so tests can address this button directly.
                key: const ValueKey<String>('export-draft'),
                onPressed: shelfBusy ? null : _exportDraft,
                icon: const Icon(Icons.bolt, size: 22),
                label: const Text('Export draft (fast, half size)'),
              ),
            ),
            const SizedBox(height: 4),
            // What a draft is for — and what it is not for.
            const Text(
              'Half size and faster — for checking and sharing '
              'quickly. Use Export for the final video.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 12),
            // GIF: the whole project as a short animated picture.
            SizedBox(
              height: 48,
              child: OutlinedButton.icon(
                // A key so tests can address this button directly.
                key: const ValueKey<String>('export-gif'),
                onPressed: shelfBusy ? null : _exportGif,
                icon: const Icon(Icons.gif_box_outlined, size: 22),
                label: const Text('Export as GIF'),
              ),
            ),
            // The GIF length limit, printed BEFORE export — and
            // only when this project actually runs past it, so a
            // short video is never warned about a cap it never
            // meets.
            if (_state.project.totalDuration >
                FfmpegCommandBuilder.gifMaxDuration) ...[
              const SizedBox(height: 4),
              const Text(
                'GIFs are short — only the first 20 seconds are used.',
                style: TextStyle(fontSize: 12),
              ),
            ],
            const SizedBox(height: 12),
            // Audio only: the finished soundtrack as an .m4a file.
            SizedBox(
              height: 48,
              child: OutlinedButton.icon(
                // A key so tests can address this button directly.
                key: const ValueKey<String>('export-audio-only'),
                onPressed: shelfBusy ? null : _exportAudioOnly,
                icon: const Icon(Icons.audiotrack, size: 22),
                label: const Text('Save audio only'),
              ),
            ),
            const SizedBox(height: 4),
            // Where the sound goes, in plain words.
            const Text(
              'Just the sound — the music and everything mixed in '
              '— saved as an audio file in the Music/Editor album.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  // The tool line: ONE horizontal row of big icon+label buttons, fixed
  // at the bottom of the screen, CapCut style. The row scrolls sideways
  // when the phone is too narrow for all the standing tools at once.
  //
  // Which tools stand in the row — and in what order — is the user's
  // own arrangement (settings/tool_line.dart, wave 41), loaded into
  // _toolLine when the editor opens and re-read when the user comes
  // back from Settings. Export is NOT part of the arrangement: it
  // stands pinned after the user's tools, exactly where it always
  // stood (and it also lives in the header), so it can never be
  // tidied away. With no saved arrangement the layout is the default
  // — every tool, in the app's order — and the row is exactly the
  // row this screen has always shown.
  Widget _buildToolLine() {
    // The project and selection, for enabling/disabling tools.
    final project = _state.project;
    final selected = _state.selectedClip;
    // Where the selected clip sits in the timeline (for Move tools).
    final clips = project.clips;
    final index =
        selected == null ? -1 : clips.indexWhere((c) => c.id == selected.id);
    // Busy states disable the tools that would conflict with them.
    final busy = _importing || _exporting;

    return SafeArea(
      top: false,
      child: Container(
        // The tool line sits on the page's own near-black with a
        // hairline top divider (wave 28: the design's tool bar
        // is the background itself, the panels above it carry
        // the raised surface instead).
        decoration: const BoxDecoration(
          color: AppColors.background,
          border: Border(top: BorderSide(color: AppColors.divider)),
        ),
        height: 84,
        child: ListView(
          // A key so tests (and future tooling) can address this row
          // directly — it is the one fixed line everything hangs off.
          key: const ValueKey<String>('tool-line'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          children: [
            // The user's tools, in their order (wave 41): one
            // button each, built by _toolButtonFor.
            for (final tool in _toolLine.tools)
              _toolButtonFor(
                tool,
                busy: busy,
                selected: selected,
                selectedIndex: index,
                clipCount: clips.length,
              ),
            // Export: pinned after the user's tools (see the
            // method's note) — starts the render (its panel
            // opens by itself).
            _toolButton(
              icon: const Icon(Icons.movie_creation_outlined, size: 26),
              label: 'Export',
              selected: _panelToShow() == _ToolPanel.export,
              onPressed: busy || project.isEmpty ? null : _export,
            ),
          ],
        ),
      ),
    );
  }

  // One tool-line button for [tool]: the very button the row has
  // always built for it — same icon, same label, same panel, same
  // enabled rules. The arrangement (wave 41) only decides WHICH
  // of these stand in the row, and in what order; nothing about
  // a tool itself changes. [busy], [selected], [selectedIndex]
  // and [clipCount] are the row's shared facts, computed once in
  // _buildToolLine.
  Widget _toolButtonFor(
    EditorTool tool, {
    required bool busy,
    required Clip? selected,
    required int selectedIndex,
    required int clipCount,
  }) {
    // The selected clip's place, under the short name the Move
    // buttons were written with.
    final index = selectedIndex;
    switch (tool.id) {
      case 'addVideo':
        // Add Video: the starting tool — imports one or more clips.
        return _toolButton(
          icon: _importing
              ? const SizedBox(
                  width: 26,
                  height: 26,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.add_circle_outline, size: 26),
          label: 'Add Video',
          onPressed: busy ? null : _addVideos,
        );
      case 'trim':
        // Trim: opens the trim sliders panel for the selected clip.
        return _toolButton(
          icon: const Icon(Icons.content_cut_outlined, size: 26),
          label: 'Trim',
          selected: _openPanel == _ToolPanel.trim,
          onPressed: busy ? null : () => _togglePanel(_ToolPanel.trim),
        );
      case 'split':
        // Split: cuts the selected clip at the split point —
        // the Trim panel's Split point slider position for
        // this clip, which is the middle of its used part
        // until the user moves it (and snaps onto markers),
        // so one tap still behaves exactly as v1.0 did for a
        // clip whose point was never set.
        return _toolButton(
          icon: const Icon(Icons.call_split, size: 26),
          label: 'Split',
          onPressed: busy || selected == null
              ? null
              : () => _state.splitClip(
                    selected.id,
                    _state.splitOffsetFor(selected),
                  ),
        );
      case 'delete':
        // Delete: removes the selected clip from the timeline.
        return _toolButton(
          icon: const Icon(Icons.delete_outline, size: 26),
          label: 'Delete',
          onPressed: busy || selected == null
              ? null
              : () => _state.deleteClip(selected.id),
        );
      case 'moveLeft':
        // Move Left: swaps the selected clip with the one before it.
        return _toolButton(
          icon: const Icon(Icons.arrow_back, size: 26),
          label: 'Move Left',
          onPressed: busy || index <= 0
              ? null
              : () => _state.moveClip(index, index - 1),
        );
      case 'moveRight':
        // Move Right: swaps the selected clip with the one after it.
        return _toolButton(
          icon: const Icon(Icons.arrow_forward, size: 26),
          label: 'Move Right',
          onPressed: busy || index < 0 || index >= clipCount - 1
              ? null
              : () => _state.moveClip(index, index + 1),
        );
      case 'size':
        // Size: opens the canvas shape panel.
        return _toolButton(
          icon: const Icon(Icons.aspect_ratio, size: 26),
          label: 'Size',
          selected: _openPanel == _ToolPanel.size,
          onPressed: busy ? null : () => _togglePanel(_ToolPanel.size),
        );
      case 'filters':
        // Filters: opens the colour look panel (presets + sliders).
        return _toolButton(
          icon: const Icon(Icons.tune, size: 26),
          label: 'Filters',
          selected: _openPanel == _ToolPanel.filters,
          onPressed: busy ? null : () => _togglePanel(_ToolPanel.filters),
        );
      case 'effects':
        // Effects: opens the per-clip effect cards (vignette,
        // mirror, slow zoom, ...) for the selected clip.
        return _toolButton(
          icon: const Icon(Icons.auto_fix_high, size: 26),
          label: 'Effects',
          selected: _openPanel == _ToolPanel.effects,
          onPressed: busy ? null : () => _togglePanel(_ToolPanel.effects),
        );
      case 'speed':
        // Speed: opens the speed choices for the selected clip.
        return _toolButton(
          icon: const Icon(Icons.speed, size: 26),
          label: 'Speed',
          selected: _openPanel == _ToolPanel.speed,
          onPressed: busy ? null : () => _togglePanel(_ToolPanel.speed),
        );
      case 'transition':
        // Transition: opens the join transition choices.
        return _toolButton(
          icon: const Icon(Icons.swap_horiz, size: 26),
          label: 'Transition',
          selected: _openPanel == _ToolPanel.transition,
          onPressed:
              busy ? null : () => _togglePanel(_ToolPanel.transition),
        );
      case 'text':
        // Text: opens the title editor (words + look + timing).
        return _toolButton(
          icon: const Icon(Icons.text_fields, size: 26),
          label: 'Text',
          selected: _openPanel == _ToolPanel.text,
          onPressed: busy ? null : () => _togglePanel(_ToolPanel.text),
        );
      case 'captions':
        // Captions: opens the manual captions panel (the
        // hand-typed lines, their windows and their style).
        return _toolButton(
          icon: const Icon(Icons.subtitles_outlined, size: 26),
          label: 'Captions',
          selected: _openPanel == _ToolPanel.captions,
          onPressed:
              busy ? null : () => _togglePanel(_ToolPanel.captions),
        );
      case 'sticker':
        // Sticker: opens the sticker grids (emoji + badges) with
        // the sticker's position / size / timing choices.
        return _toolButton(
          icon: const Icon(Icons.emoji_emotions_outlined, size: 26),
          label: 'Sticker',
          selected: _openPanel == _ToolPanel.sticker,
          onPressed: busy ? null : () => _togglePanel(_ToolPanel.sticker),
        );
      case 'overlay':
        // Overlay: opens the picture-in-picture panel (one
        // extra video or photo over the video, for part of
        // its length).
        return _toolButton(
          icon: const Icon(Icons.picture_in_picture_alt_outlined, size: 26),
          label: 'Overlay',
          selected: _openPanel == _ToolPanel.overlay,
          onPressed: busy ? null : () => _togglePanel(_ToolPanel.overlay),
        );
      case 'audio':
        // Audio: opens the background music panel (file + volume
        // + the video-sound mute switch).
        return _toolButton(
          icon: const Icon(Icons.music_note, size: 26),
          label: 'Audio',
          selected: _openPanel == _ToolPanel.audio,
          onPressed: busy ? null : () => _togglePanel(_ToolPanel.audio),
        );
      case 'quality':
        // Quality: opens the 720p/1080p panel.
        return _toolButton(
          icon: const Icon(Icons.high_quality, size: 26),
          label: 'Quality',
          selected: _openPanel == _ToolPanel.quality,
          onPressed:
              busy ? null : () => _togglePanel(_ToolPanel.quality),
        );
      default:
        // Unreachable: the layout only ever holds the model's
        // own ids (settings/tool_line.dart cleans every load).
        // An empty slot is the honest failure if that ever
        // changed — never a wrong tool.
        return const SizedBox.shrink();
    }
  }

  // One tool-line button: a big icon over a short label, in a fixed
  // width so the row reads evenly. The open tool is marked CapCut /
  // Edits style (Wave R1): its icon sits on an accent-tinted pill and
  // its label takes the accent colour, so the user sees which panel
  // is theirs at a glance. Disabled tools keep their greyed look.
  Widget _toolButton({
    required Widget icon,
    required String label,
    required VoidCallback? onPressed,
    bool selected = false,
  }) {
    // The shared Wave 21 tool button supplies the tile, label
    // and selected treatment for both editors.
    return ToolButton(
      icon: icon,
      label: label,
      onPressed: onPressed,
      selected: selected,
    );
  }
}

// One timeline card (Wave R1): a filmstrip when the clip's still
// frames have been extracted, the plain name + length card until
// then — and permanently when extraction yields nothing.
//
// The card owns its frame loading: it asks the ThumbnailService for
// its clip's frames when it appears (and again when the clip's trim
// window changes, since a re-trim shows different frames), and
// swaps the icon content for the filmstrip when they arrive. The
// service caches on disk and never throws, so a failed extraction
// simply leaves the icon card in place.
class _TimelineCard extends StatefulWidget {
  const _TimelineCard({
    required this.clip,
    required this.index,
    required this.isSelected,
    required this.accent,
    required this.thumbnails,
    required this.onTap,
  });

  // The clip this card stands for.
  final Clip clip;

  // The clip's position on the timeline (shown as "1.", "2.", … on
  // the icon card).
  final int index;

  // True when this card is the selected clip (accent outline).
  final bool isSelected;

  // The theme accent, for the selection outline.
  final Color accent;

  // The frame extractor (the screen's shared service).
  final ThumbnailService thumbnails;

  // Tapping the card selects its clip.
  final VoidCallback onTap;

  @override
  State<_TimelineCard> createState() => _TimelineCardState();
}

class _TimelineCardState extends State<_TimelineCard> {
  // The extracted frames, oldest first. Null = not loaded yet (the
  // icon card shows); an empty list = extraction yielded nothing
  // (the icon card stays for good); a non-empty list = filmstrip.
  List<File>? _frames;

  // The clip + trim window the current load belongs to, so a late
  // answer for an old window never overwrites a newer card state.
  String _loadKey = '';

  // The identity of one load: the clip id plus both trim ends. A
  // re-trim replaces the Clip object but keeps the id, so the trim
  // ends are what actually change the frames.
  String _keyFor(Clip clip) =>
      '${clip.id}|${clip.trimStart.inMicroseconds}|'
      '${clip.trimEnd.inMicroseconds}';

  @override
  void initState() {
    super.initState();
    // Start pulling this clip's frames right away.
    _load();
  }

  @override
  void didUpdateWidget(_TimelineCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A different clip (or the same clip re-trimmed): the frames on
    // show belong to the old window — load the new one's.
    if (_keyFor(widget.clip) != _loadKey) _load();
  }

  // Asks the service for the current clip's frames and, when they
  // arrive, swaps the card to the filmstrip (or settles it on the
  // icon card when the answer is empty).
  void _load() {
    // Remember which window this load answers for.
    final key = _keyFor(widget.clip);
    _loadKey = key;
    // Back to "not loaded yet" while the new window's frames come.
    _frames = null;
    widget.thumbnails.thumbnailsFor(widget.clip).then((files) {
      // A newer load (or a disposed card) makes this answer stale.
      if (!mounted || _loadKey != key) return;
      setState(() => _frames = files);
    });
  }

  @override
  Widget build(BuildContext context) {
    // The frames, when the load has finished with some.
    final frames = _frames;
    // True when the filmstrip should show.
    final hasFrames = frames != null && frames.isNotEmpty;
    // True when this card's clip is ignored: out of the export,
    // but still on the timeline — the card says so at a glance.
    final ignored = widget.clip.ignored;
    return InkWell(
      onTap: widget.onTap,
      child: Container(
        // Fixed card size: the strip's height, the width every card
        // has always had (frames crop to fill, however long the
        // clip is).
        width: 120,
        height: 84,
        decoration: BoxDecoration(
          color: widget.isSelected
              ? widget.accent.withValues(alpha: 0.18)
              : AppColors.surfaceRaised,
          // The design's selection mark: a 3px accent outline on
          // the selected clip (wave 28; it was 2px), the clips
          // themselves rounded at 10.
          border: Border.all(
            color: widget.isSelected ? widget.accent : AppColors.divider,
            width: widget.isSelected ? 3 : 1,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Stack(
          children: [
            // The card's content (filmstrip or icon look), dimmed
            // while the clip is ignored — struck out of the export,
            // visibly still here.
            Positioned.fill(
              child: Opacity(
                opacity: ignored ? 0.45 : 1,
                child: hasFrames
                    ? _buildFilmstrip(frames)
                    : _buildIconContent(),
              ),
            ),
            // The Ignored tag: top-left, on the same dark chip the
            // filmstrip's length uses, so it stays readable over
            // bright frames and plain cards alike.
            if (ignored)
              Positioned(
                left: 4,
                top: 4,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    'Ignored',
                    style: TextStyle(
                      fontSize: 11,
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // The filmstrip: the frames laid side by side filling the whole
  // card (hairline gaps between them, like frames of film), with
  // the clip's used length on a small dark chip at the bottom-right.
  Widget _buildFilmstrip(List<File> frames) {
    return ClipRRect(
      // Just inside the card's own rounding, so the frames' corners
      // follow the card's shape.
      borderRadius: BorderRadius.circular(9),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // The frames themselves, each cropped to fill its share.
          Row(
            children: [
              for (var i = 0; i < frames.length; i++) ...[
                // A hairline between neighbouring frames.
                if (i > 0) const SizedBox(width: 1),
                Expanded(
                  child: Image.file(
                    frames[i],
                    fit: BoxFit.cover,
                    // A frame file that vanished or cannot decode
                    // shows as plain dark card, never an error box.
                    errorBuilder: (_, _, _) =>
                        const ColoredBox(color: Colors.black26),
                  ),
                ),
              ],
            ],
          ),
          // The used length, bottom-right, on its dark chip so it
          // stays readable over bright frames.
          Positioned(
            right: 4,
            bottom: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                formatDuration(widget.clip.effectiveDuration),
                style: const TextStyle(
                  fontSize: 11,
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // The plain card (loading, or extraction yielded nothing): order
  // number + file name at the top, the used length at the bottom —
  // exactly the card the timeline has always shown.
  Widget _buildIconContent() {
    // The clip this card stands for.
    final clip = widget.clip;
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Order number + file name (two lines at most). An
          // ignored clip's name is struck through — the card's
          // own small print of "out of the export" (the dimming
          // and the Ignored tag in build() say it for the
          // filmstrip, which has no name to strike).
          Text(
            '${widget.index + 1}. ${clip.fileName}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              decoration:
                  clip.ignored ? TextDecoration.lineThrough : null,
            ),
          ),
          const Spacer(),
          // The clip's used length.
          Text(
            formatDuration(clip.effectiveDuration),
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

// The Filters panel's scope picture (wave 22): one scope view of
// the graded preview frame, in a dark rounded box the width of
// the panel. It owns its loading exactly like the preset tiles:
// it asks the ScopeService when it appears (and again when the
// clip, its trim window, the scope kind or the grade changes),
// showing the scope's name on the dark box until the picture
// lands — and forever when no scope can be made (a failed
// render). Measuring never blocks grading: the panel around it
// stays fully usable while the scope renders.
class _ScopeView extends StatefulWidget {
  const _ScopeView({
    required this.clip,
    required this.kind,
    required this.gradeChain,
    required this.scopes,
  });

  // The clip whose frame the scope measures.
  final Clip clip;

  // Which scope to draw (Histogram / Waveform / Vectorscope).
  final ScopeKind kind;

  // The grade chain the frame runs through before the scope
  // filter (null = the plain frame). Part of the load key: a
  // changed grade re-renders the scope.
  final String? gradeChain;

  // The scope renderer (the screen's shared service).
  final ScopeService scopes;

  @override
  State<_ScopeView> createState() => _ScopeViewState();
}

class _ScopeViewState extends State<_ScopeView> {
  // The rendered scope picture. Null = not loaded yet, or no
  // scope could be made — the box shows the scope's name.
  File? _scope;

  // The clip + trim + kind + grade the current load belongs to,
  // so a late answer for an old state never overwrites a newer
  // picture.
  String _loadKey = '';

  // The identity of one load: the clip and both trim ends (a
  // re-trim shows a different frame), the scope kind, and the
  // grade chain itself (a changed grade measures a changed
  // picture).
  String get _key =>
      '${widget.clip.id}|${widget.clip.trimStart.inMicroseconds}|'
      '${widget.clip.trimEnd.inMicroseconds}|${widget.kind.name}|'
      '${widget.gradeChain ?? ''}';

  @override
  void initState() {
    super.initState();
    // Start pulling this scope right away.
    _load();
  }

  @override
  void didUpdateWidget(_ScopeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A different clip, kind or grade: the picture on show
    // belongs to the old measurement — load the new one.
    if (_key != _loadKey) _load();
  }

  // Asks the service for the current scope and swaps it in when
  // it lands.
  void _load() {
    // Remember which state this load answers for.
    final key = _key;
    _loadKey = key;
    // Back to "not loaded yet" while the new scope comes.
    _scope = null;
    widget.scopes
        .scopeFor(widget.clip, widget.kind, gradeChain: widget.gradeChain)
        .then((file) {
      // A newer load (or a disposed view) makes this answer stale.
      if (!mounted || _loadKey != key) return;
      setState(() => _scope = file);
    });
  }

  @override
  Widget build(BuildContext context) {
    // The scope picture, when one has landed.
    final scope = _scope;
    return Container(
      // A key so tests can address the scope box directly.
      key: const ValueKey<String>('scope-view'),
      width: double.infinity,
      height: 190,
      decoration: BoxDecoration(
        color: Colors.black,
        borderRadius: BorderRadius.circular(10),
      ),
      // The rounded-corner clip: a ClipRRect (this file's own
      // Clip model shadows dart:ui's Clip enum, so the container's
      // clipBehavior cannot be named here).
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: scope == null
            // Not loaded (or unmeasurable): the scope's name on
            // the dark box, centred — the tile's name-only look.
            ? Center(
                child: Text(
                  widget.kind.label,
                  style: const TextStyle(color: Colors.white54),
                ),
              )
            // The scope itself, fitted whole into the box (scopes
            // have different natural shapes; none may be cropped —
            // a cropped scope would misread).
            : Image.file(scope, fit: BoxFit.contain),
      ),
    );
  }
}

// The Filters panel's Before/After compare strip (wave 56):
// the selected clip's first frame under the project's CURRENT
// look — the fix chain ahead of the look's full chain, composed
// by the panel exactly as the Scopes section composes it and
// asked through the FilterPreviewService's chain route, so the
// strip is the same picture the tiles and scopes read, only
// bigger. Standing on the picture is a hold button: while a
// finger holds it, the strip shows the SAME frame with NO
// grade at all — no preset or LUT, no adjustments, no
// Character, no Fix — and an "Original" tag stands on the
// picture; letting go brings the graded picture back (it is
// kept, so the release needs no new render). The original is
// asked through the service's by-preset route with the None
// preset: a neutral FilterSettings (the model's default)
// carries that preset and no chain, so the None ask IS the
// neutral-look ask, and the service answers it with the plain
// frame itself through the same cache machinery as every
// other preview — no second renderer exists for this.
//
// Holding is LOOKING, never editing: nothing here touches the
// project, before, during or after a hold. Two honest limits,
// owned here:
//   * At partial Intensity the export blends the grade with
//     the original; the strip reads the grade at full
//     strength — the same simplification the preset tiles and
//     the Scopes section already make.
//   * The editor's main preview (the player above the panel)
//     is NOT part of this: the panel's own preview picture is
//     the compare surface.
// When no preview can be made (the service answers null), the
// strip shows its plain box, and holding simply has nothing
// extra to show: no tag stands over a graded picture claiming
// to be the original, and no fake picture is ever drawn.
class _FilterCompareStrip extends StatefulWidget {
  const _FilterCompareStrip({
    required this.clip,
    required this.previews,
    required this.gradeChain,
  });

  // The clip whose frame the strip shows (the panel's selected
  // clip; the panel builds the strip only when one exists).
  final Clip clip;

  // The preview renderer (the screen's shared service).
  final FilterPreviewService previews;

  // The current look's full chain (the fix ahead of the look),
  // or null when neither applies — the graded picture is then
  // the plain frame itself.
  final String? gradeChain;

  @override
  State<_FilterCompareStrip> createState() => _FilterCompareStripState();
}

class _FilterCompareStripState extends State<_FilterCompareStrip> {
  // The graded picture (the current look on the frame). Null =
  // not landed yet, or none could be made.
  File? _graded;

  // The clip + trim + look the graded load belongs to, so a
  // late answer for an old state never overwrites a newer one.
  String _gradedKey = '';

  // The plain frame (the neutral look's picture). Null = not
  // asked yet, or none could be made.
  File? _original;

  // The clip + trim the plain-frame load belongs to.
  String _originalKey = '';

  // True while the hold button is held down.
  bool _holding = false;

  // The identity of the graded load: the clip and both trim
  // ends plus the look's chain (a changed look re-renders).
  String get _gradedKeyNow =>
      '${widget.clip.id}|${widget.clip.trimStart.inMicroseconds}|'
      '${widget.clip.trimEnd.inMicroseconds}|${widget.gradeChain ?? ''}';

  // The identity of the plain-frame load: the clip and its
  // trim window only (the plain frame knows no look).
  String get _originalKeyNow =>
      '${widget.clip.id}|${widget.clip.trimStart.inMicroseconds}|'
      '${widget.clip.trimEnd.inMicroseconds}';

  @override
  void initState() {
    super.initState();
    // Start pulling the graded picture right away.
    _loadGraded();
  }

  @override
  void didUpdateWidget(_FilterCompareStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A different clip, trim or look: the picture on show
    // belongs to the old state — load the new one. A plain
    // frame loaded for a different frame is dropped with it.
    if (_gradedKeyNow != _gradedKey) {
      if (_originalKeyNow != _originalKey) _original = null;
      _loadGraded();
    }
  }

  // Asks the service for the graded picture: by chain while a
  // look stands (keyed by the chain's own tag, so two looks
  // never share a render), by the None preset when none does
  // (the plain frame IS the graded picture then).
  void _loadGraded() {
    // Remember which state this load answers for.
    final key = _gradedKeyNow;
    _gradedKey = key;
    // Back to "not landed yet" while the new picture comes.
    _graded = null;
    // The ask itself, through the one preview service.
    final chain = widget.gradeChain;
    final ask = chain == null
        ? widget.previews.previewFor(widget.clip, VideoFilterPreset.none)
        : widget.previews.previewForChain(
            widget.clip,
            chain,
            'yourlook_${_chainTag(chain)}',
          );
    ask.then((file) {
      // A newer load (or a disposed strip) makes this stale.
      if (!mounted || _gradedKey != key) return;
      setState(() => _graded = file);
    });
  }

  // Asks the service for the plain frame: the neutral look's
  // picture (see the class comment — the None ask is the
  // neutral-look ask, answered with the frame itself).
  void _loadOriginal() {
    // Remember which frame this load answers for.
    final key = _originalKeyNow;
    _originalKey = key;
    widget.previews
        .previewFor(widget.clip, VideoFilterPreset.none)
        .then((file) {
      // A newer load (or a disposed strip) makes this stale.
      if (!mounted || _originalKey != key) return;
      setState(() => _original = file);
    });
  }

  // A short stable tag naming one chain, for the chain route's
  // cache key: the same DJB2 walk the panel's fix tag uses, so
  // the same chain always maps to the same tag.
  static String _chainTag(String chain) {
    // DJB2 over the chain's own text.
    var hash = 5381;
    for (final unit in chain.codeUnits) {
      hash = ((hash * 33) + unit) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16);
  }

  // The finger went down on the hold button: the original
  // comes on show, asking for it first when this frame's plain
  // picture has not landed (a failed ask is simply retried on
  // the next hold — the service's cache may have it by then).
  void _holdStart() {
    setState(() => _holding = true);
    if (_original == null) _loadOriginal();
  }

  // The finger left the hold button (or the gesture was
  // cancelled): the graded picture returns.
  void _holdEnd() {
    if (!_holding) return;
    setState(() => _holding = false);
  }

  @override
  Widget build(BuildContext context) {
    // The original is on show only while held AND its picture
    // actually landed: in the render-failed world holding has
    // nothing extra to show, and no tag stands over the graded
    // picture claiming to be the original.
    final showingOriginal = _holding && _original != null;
    // The picture on show: the original while it stands, the
    // graded picture otherwise.
    final picture = showingOriginal ? _original : _graded;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Air between the Fix section and this one.
        const SizedBox(height: 14),
        // The section's title, in the Scopes section's style.
        const Text(
          'Your look',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        // What the strip is, in one plain line.
        const Text(
          'Your clip with the look it has now. Hold the button '
          'to see the same frame with nothing on it.',
          style: TextStyle(fontSize: 12),
        ),
        const SizedBox(height: 8),
        // The picture box: the frame cover-cropped like the
        // tiles, with the tag and the hold button standing on
        // it. Until a picture lands (and forever when none can
        // be made) the box is the panel's raised surface.
        Container(
          // A key so tests can address the strip directly.
          key: const ValueKey<String>('filters-compare'),
          height: 148,
          decoration: BoxDecoration(
            color: AppColors.surfaceRaised,
            border: Border.all(color: AppColors.divider),
            borderRadius: BorderRadius.circular(14),
          ),
          child: ClipRRect(
            // The picture follows the box's rounding.
            borderRadius: BorderRadius.circular(13),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // The frame itself, cropped to fill the box.
                if (picture != null)
                  Image.file(
                    picture,
                    fit: BoxFit.cover,
                    // A preview file that vanished or cannot
                    // decode shows as the plain box, never an
                    // error box.
                    errorBuilder: (_, _, _) =>
                        const ColoredBox(color: Colors.white10),
                  ),
                // The Original tag, standing only while the
                // original picture is on show.
                if (showingOriginal)
                  const Positioned(
                    left: 8,
                    top: 8,
                    child: OriginalTag(),
                  ),
                // The hold button, bottom-right on the picture.
                Positioned(
                  right: 8,
                  bottom: 8,
                  child: HoldOriginalButton(
                    // A key so tests can hold the very button.
                    buttonKey:
                        const ValueKey<String>('filters-compare-hold'),
                    held: _holding,
                    onHoldStart: _holdStart,
                    onHoldEnd: _holdEnd,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// One tile of the Filters panel's visual preset library (the
// library wave): the selected clip's own frame with this tile's
// preset applied, the preset's name on a dark bar at the tile's
// bottom, rounded corners, and an accent outline while the preset
// is the project's applied one — the presentation from the owner's
// CapCut screenshots. The FIRST tile ("None") is special: a plain
// dark tile with a no-entry mark, and tapping it clears the grade.
//
// The tile owns its preview loading, like the timeline card owns
// its frames: it asks the FilterPreviewService when it appears
// (and again when the clip or its trim window changes), showing a
// name-only tile until the graded picture lands — and forever when
// no preview can be made (no clip, a failed render). Applying a
// preset never waits for its preview.
class _FilterPresetTile extends StatefulWidget {
  const _FilterPresetTile({
    required this.preset,
    required this.clip,
    required this.previews,
    required this.isSelected,
    required this.accent,
    required this.onTap,
    this.chainPrefix,
    this.previewTag = '',
  });

  // The preset this tile stands for.
  final VideoFilterPreset preset;

  // The clip whose frame the preview grades (null = no clip, so no
  // preview is possible and the tile is name-only).
  final Clip? clip;

  // The preview renderer (the screen's shared service).
  final FilterPreviewService previews;

  // The project's active fix chain, when a fix is on: the tile
  // then previews the preset ON the fixed picture, through the
  // chain route. Null = no fix — the tile asks by preset, exactly
  // as it always has.
  final String? chainPrefix;

  // A tag naming the fix (part of the load key and the chain
  // route's cache key), so a changed fix re-renders the tile and
  // never reuses an unfixed preview. Empty with no fix.
  final String previewTag;

  // True when this preset is the project's applied grade.
  final bool isSelected;

  // The theme accent, for the selection outline.
  final Color accent;

  // Tapping the tile applies (or, for None, clears) the preset.
  final VoidCallback onTap;

  @override
  State<_FilterPresetTile> createState() => _FilterPresetTileState();
}

class _FilterPresetTileState extends State<_FilterPresetTile> {
  // The rendered preview picture. Null = not loaded yet, or no
  // preview could be made — the tile shows its name-only look.
  File? _preview;

  // The clip + trim + preset the current load belongs to, so a
  // late answer for an old state never overwrites a newer tile.
  String _loadKey = '';

  // The identity of one load: the clip and both trim ends (a
  // re-trim shows a different frame) plus the preset itself —
  // and the fix's tag while a fix is on, so setting or changing
  // the fix re-renders every tile.
  String _keyFor(Clip? clip) => clip == null
      ? 'noclip|${widget.preset.name}|${widget.previewTag}'
      : '${clip.id}|${clip.trimStart.inMicroseconds}|'
          '${clip.trimEnd.inMicroseconds}|${widget.preset.name}'
          '|${widget.previewTag}';

  @override
  void initState() {
    super.initState();
    // Start pulling this tile's preview right away.
    _load();
  }

  @override
  void didUpdateWidget(_FilterPresetTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A different clip (or the same clip re-trimmed): the picture
    // on show belongs to the old frame — load the new one.
    if (_keyFor(widget.clip) != _loadKey) _load();
  }

  // Asks the service for the current preview and swaps it in when
  // it lands. The None tile never asks (its look is the dark tile
  // itself), and neither does a tile with no clip to grade.
  void _load() {
    // Remember which state this load answers for.
    final key = _keyFor(widget.clip);
    _loadKey = key;
    // Back to "not loaded yet" while the new preview comes.
    _preview = null;
    // The two no-preview cases settle immediately. (The None
    // tile stays picture-less even with a fix on: its face is the
    // "no look" mark, and the fix is not a look.)
    final clip = widget.clip;
    if (clip == null || widget.preset == VideoFilterPreset.none) return;
    // With a fix on, the ask goes by CHAIN — the fix ahead of
    // this preset's own chain — keyed by the preset's name plus
    // the fix's tag; with no fix, the plain by-preset ask, as
    // always.
    final prefix = widget.chainPrefix;
    final ask = prefix != null
        ? widget.previews.previewForChain(
            clip,
            '$prefix,'
            '${FilterSettings(preset: widget.preset).ffmpegChain}',
            '${widget.preset.name}_${widget.previewTag}',
          )
        : widget.previews.previewFor(clip, widget.preset);
    ask.then((file) {
      // A newer load (or a disposed tile) makes this answer stale.
      if (!mounted || _loadKey != key) return;
      setState(() => _preview = file);
    });
  }

  @override
  Widget build(BuildContext context) {
    // The preset this tile stands for.
    final preset = widget.preset;
    // The rendered preview, when one has landed.
    final preview = _preview;
    return InkWell(
      onTap: widget.onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        decoration: BoxDecoration(
          // The None tile is plain dark; the others sit on the
          // raised design surface until their picture covers them.
          color: preset == VideoFilterPreset.none
              ? Colors.black38
              : AppColors.surfaceRaised,
          border: Border.all(
            color: widget.isSelected ? widget.accent : AppColors.divider,
            width: widget.isSelected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(14),
        ),
        child: ClipRRect(
          // The picture and the name bar follow the tile's rounding.
          borderRadius: BorderRadius.circular(13),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // The graded frame itself, cropped to fill the tile.
              if (preview != null)
                Image.file(
                  preview,
                  fit: BoxFit.cover,
                  // A preview file that vanished or cannot decode
                  // shows as the plain tile, never an error box.
                  errorBuilder: (_, _, _) =>
                      const ColoredBox(color: Colors.white10),
                ),
              // The None tile's no-entry mark, centred.
              if (preset == VideoFilterPreset.none)
                const Center(
                  child: Icon(Icons.block, size: 30, color: Colors.white54),
                ),
              // The name bar: the preset's name over a bottom
              // gradient scrim, so it reads as part of the photo
              // rather than as a flat pasted strip.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding:
                      const EdgeInsets.fromLTRB(6, 12, 6, 4),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0),
                        Colors.black.withValues(alpha: 0.78),
                      ],
                    ),
                  ),
                  child: Text(
                    preset.label,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// The Filters grid's LUT tile — the grade slot's second source,
// sitting right after the preset tiles in the same visual family:
// the selected clip's own frame with the loaded LUT applied (via
// the preview service's chain route, the same lut3d chain the
// export composes), the LUT's name on the bottom bar, and the
// accent outline while the LUT is the project's grade.
//
// While NO LUT is loaded the tile is the "Add LUT" invitation: an
// upload mark and its label, on the panel's neutral fill. Tapping
// it (in either state) opens the .cube picker — a tap on the
// loaded tile therefore REPLACES the LUT; the None tile is how a
// LUT is removed. The tile owns its preview loading exactly like
// the preset tiles do: it asks when it appears (and when the clip,
// its trim, or the LUT changes), showing a name-only tile until
// the graded picture lands — and forever when no preview can be
// made (no clip, a failed render). Loading a LUT never waits for
// its preview.
class _FilterLutTile extends StatefulWidget {
  const _FilterLutTile({
    required this.clip,
    required this.previews,
    required this.chain,
    required this.cacheKey,
    required this.lutName,
    required this.isSelected,
    required this.accent,
    required this.onTap,
  });

  // The clip whose frame the preview grades (null = no clip, so
  // no preview is possible and the tile is name-only).
  final Clip? clip;

  // The preview renderer (the screen's shared service).
  final FilterPreviewService previews;

  // The loaded LUT's filter chain (null = no LUT loaded: the
  // tile shows its "Add LUT" face and asks for no preview).
  final String? chain;

  // The preview cache key for this LUT (its stored file's name —
  // unique per import, so a replaced LUT never inherits the old
  // one's preview). Empty while no LUT is loaded.
  final String cacheKey;

  // The loaded LUT's display name (null = no LUT loaded).
  final String? lutName;

  // True when the LUT is the project's applied grade.
  final bool isSelected;

  // The theme accent, for the selection outline.
  final Color accent;

  // Tapping the tile opens the .cube picker (load or replace).
  final VoidCallback onTap;

  @override
  State<_FilterLutTile> createState() => _FilterLutTileState();
}

class _FilterLutTileState extends State<_FilterLutTile> {
  // The rendered preview picture. Null = not loaded yet, or no
  // preview could be made — the tile shows its name-only look.
  File? _preview;

  // The clip + trim + LUT the current load belongs to, so a late
  // answer for an old state never overwrites a newer tile.
  String _loadKey = '';

  // The identity of one load: the clip and both trim ends (a
  // re-trim shows a different frame) plus the LUT's cache key.
  String _keyFor(Clip? clip) => clip == null
      ? 'noclip|${widget.cacheKey}'
      : '${clip.id}|${clip.trimStart.inMicroseconds}|'
          '${clip.trimEnd.inMicroseconds}|${widget.cacheKey}';

  @override
  void initState() {
    super.initState();
    // Start pulling this tile's preview right away.
    _load();
  }

  @override
  void didUpdateWidget(_FilterLutTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A different clip (or the same clip re-trimmed, or another
    // LUT): the picture on show belongs to the old state — load
    // the new one.
    if (_keyFor(widget.clip) != _loadKey) _load();
  }

  // Asks the service for the current preview and swaps it in when
  // it lands. With no LUT (no chain) or no clip there is nothing
  // to ask for — the tile keeps its invitation/name-only look.
  void _load() {
    // Remember which state this load answers for.
    final key = _keyFor(widget.clip);
    _loadKey = key;
    // Back to "not loaded yet" while the new preview comes.
    _preview = null;
    // The two no-preview cases settle immediately.
    final clip = widget.clip;
    final chain = widget.chain;
    if (clip == null || chain == null) return;
    widget.previews
        .previewForChain(clip, chain, widget.cacheKey)
        .then((file) {
      // A newer load (or a disposed tile) makes this answer stale.
      if (!mounted || _loadKey != key) return;
      setState(() => _preview = file);
    });
  }

  @override
  Widget build(BuildContext context) {
    // The loaded LUT's name (null = the "Add LUT" face).
    final lutName = widget.lutName;
    // The rendered preview, when one has landed.
    final preview = _preview;
    return InkWell(
      onTap: widget.onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        decoration: BoxDecoration(
          // The raised design surface until the graded picture
          // covers it — the preset tiles' habit.
          color: AppColors.surfaceRaised,
          border: Border.all(
            color: widget.isSelected ? widget.accent : AppColors.divider,
            width: widget.isSelected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(14),
        ),
        child: ClipRRect(
          // The picture and the name bar follow the tile's rounding.
          borderRadius: BorderRadius.circular(13),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // The LUT-graded frame itself, cropped to fill.
              if (preview != null)
                Image.file(
                  preview,
                  fit: BoxFit.cover,
                  // A preview file that vanished or cannot decode
                  // shows as the plain tile, never an error box.
                  errorBuilder: (_, _, _) =>
                      const ColoredBox(color: Colors.white10),
                ),
              // The unloaded tile's invitation mark, centred: an
              // upload glyph over the neutral fill.
              if (lutName == null)
                const Center(
                  child: Icon(
                    Icons.upload_file,
                    size: 30,
                    color: Colors.white54,
                  ),
                ),
              // The name bar: the LUT's name (or "Add LUT") over
              // the same gradient scrim as the preset tiles.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding:
                      const EdgeInsets.fromLTRB(6, 12, 6, 4),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0),
                        Colors.black.withValues(alpha: 0.78),
                      ],
                    ),
                  ),
                  child: Text(
                    lutName ?? 'Add LUT',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// The Text panel's Styles row: one tile per built-in title
// RECIPE (models/title_style_preset.dart), each showing the word
// "Title" rendered by the title PNG renderer in that recipe —
// its style, colour, size, spacing and capitals — with the
// recipe's name under it. (The recipe's ARRIVAL cannot show in a
// still; the name and the panel's Animation chips carry that.)
// The samples never change — the recipes are constants and the
// sample word is fixed — so they render once when the panel
// first opens. Until a sample lands (and if one fails), the tile
// shows the word as plain text: never blank, tappable from the
// first moment. Tapping a tile applies the whole recipe in one
// undo step; no tile is ever shown as "selected", because a
// recipe is an action, not a state — afterwards the panel's own
// controls diverge from it freely.
class _TitleStylePresetTiles extends StatefulWidget {
  const _TitleStylePresetTiles({
    required this.renderer,
    required this.onSelected,
  });

  // The PNG renderer the export itself uses.
  final TitlePngRenderer renderer;

  // Tapping a tile applies its recipe to the project's title.
  final ValueChanged<TitleStylePreset> onSelected;

  @override
  State<_TitleStylePresetTiles> createState() =>
      _TitleStylePresetTilesState();
}

class _TitleStylePresetTilesState extends State<_TitleStylePresetTiles> {
  // The rendered sample PNG path per recipe name (absent = still
  // rendering, or the render failed and the text stand-in stays).
  final Map<String, String> _paths = {};

  @override
  void initState() {
    super.initState();
    // Render the one round of samples right away.
    _render();
  }

  // Renders one sample per recipe at a small width, each into
  // its own temp file, swapping them in as they land. The
  // recipe's animation and the title's bend play no part in a
  // sample: a still cannot arrive, and the arc belongs to the
  // title being edited, not to the recipe.
  void _render() {
    for (final preset in titleStylePresets) {
      widget.renderer
          .render(
        settings: preset.applyTo(const TitleSettings(text: 'Title')),
        exportWidth: 360,
        // One file per recipe, named for it.
        outputPath: '${Directory.systemTemp.path}'
            '/editor_preset_${preset.name.replaceAll(' ', '_')}.png',
      )
          .then((path) {
        // A disposed panel makes this stale.
        if (!mounted) return;
        setState(() => _paths[preset.name] = path);
      }).catchError((Object _) {
        // A failed sample just leaves the text stand-in in place.
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Three tiles to a row: wide enough for a sample and a name,
    // in the sticker grid's shrink-wrapped shape (the panel
    // scrolls around it, the grid itself never does).
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
        childAspectRatio: 1.7,
      ),
      itemCount: titleStylePresets.length,
      itemBuilder: (context, index) =>
          _tile(titleStylePresets[index]),
    );
  }

  // One recipe's tile: its rendered sample (or the text
  // stand-in) over the recipe's name. No selection outline — see
  // the class note: a recipe is an action, not a state.
  Widget _tile(TitleStylePreset preset) {
    // This recipe's rendered sample, when it has landed.
    final path = _paths[preset.name];
    return InkWell(
      // A key so tests can address one recipe's tile directly.
      key: ValueKey<String>('title-preset-${preset.name}'),
      onTap: () => widget.onSelected(preset),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: Colors.white10,
          border: Border.all(color: Colors.white24),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          children: [
            // The sample picture, in a slot that takes whatever
            // height the tile leaves it (tiles are shorter on
            // narrow screens — a fixed slot would overflow the
            // tile there; the small-screen tests check this).
            Expanded(
              child: path != null
                  ? Image.file(
                      File(path),
                      fit: BoxFit.contain,
                      // A sample that cannot decode shows the
                      // stand-in instead of an error box.
                      errorBuilder: (_, _, _) => _standIn(preset),
                    )
                  : _standIn(preset),
            ),
            const SizedBox(height: 2),
            // The recipe's name under its sample.
            Text(
              preset.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  // The stand-in shown while a sample renders (and if it fails):
  // the sample word in the recipe's own colour and capitals —
  // the tile is never blank.
  Widget _standIn(TitleStylePreset preset) {
    return Center(
      child: Text(
        preset.allCaps ? 'TITLE' : 'Title',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontWeight: FontWeight.bold,
          color: Color(preset.color.argb),
        ),
      ),
    );
  }
}

// The Text panel's Effects row: one tile per title EFFECT
// (TitleEffect), each showing the word "Title" rendered by the
// title PNG renderer with that effect on a plain white title —
// the effect itself is the sample's whole subject. The samples
// never change (the base title is fixed), so they render once
// when the panel first opens; until one lands (and if one
// fails) the tile shows the word as plain text — never blank,
// tappable from the first moment. Unlike the Styles tiles
// above, the chosen tile IS marked: an effect is a state (one
// field of the title), not a recipe. While the title is bent
// the tiles are disabled — a bent title draws no effect, and
// the panel prints that limit under the row.
class _TitleEffectTiles extends StatefulWidget {
  const _TitleEffectTiles({
    required this.renderer,
    required this.selected,
    required this.enabled,
    required this.onSelected,
  });

  // The PNG renderer the export itself uses.
  final TitlePngRenderer renderer;

  // The title's current effect — its tile stays marked.
  final TitleEffect selected;

  // False while the title is bent: the tiles show but don't tap.
  final bool enabled;

  // Tapping a tile chooses its effect (one undo step).
  final ValueChanged<TitleEffect> onSelected;

  @override
  State<_TitleEffectTiles> createState() => _TitleEffectTilesState();
}

class _TitleEffectTilesState extends State<_TitleEffectTiles> {
  // The rendered sample PNG path per effect (absent = still
  // rendering, or the render failed and the text stand-in stays).
  final Map<TitleEffect, String> _paths = {};

  @override
  void initState() {
    super.initState();
    // Render the one round of samples right away.
    _render();
  }

  // Renders one sample per effect at a small width, each into
  // its own temp file, swapping them in as they land. The base
  // title is fixed — the word "Title", plain and white — so
  // the effect is the only thing a sample shows.
  void _render() {
    for (final effect in TitleEffect.values) {
      widget.renderer
          .render(
        settings: TitleSettings(text: 'Title', effect: effect),
        exportWidth: 360,
        // One file per effect, named for it.
        outputPath: '${Directory.systemTemp.path}'
            '/editor_effect_${effect.name}.png',
      )
          .then((path) {
        // A disposed panel makes this stale.
        if (!mounted) return;
        setState(() => _paths[effect] = path);
      }).catchError((Object _) {
        // A failed sample just leaves the text stand-in in place.
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // The theme accent, used to mark the chosen effect's tile.
    final accent = Theme.of(context).colorScheme.primary;
    // Three tiles to a row, in the Styles tiles' shape (the
    // panel scrolls around the grid, the grid itself never
    // does). The whole row dims while disabled — the bent
    // state must read as asleep, not broken.
    return Opacity(
      opacity: widget.enabled ? 1 : 0.45,
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
          childAspectRatio: 1.7,
        ),
        itemCount: TitleEffect.values.length,
        itemBuilder: (context, index) =>
            _tile(TitleEffect.values[index], accent),
      ),
    );
  }

  // One effect's tile: its rendered sample (or the text
  // stand-in) over the effect's name, outlined in the accent
  // while it is the title's chosen effect.
  Widget _tile(TitleEffect effect, Color accent) {
    // True when this effect is the title's chosen one.
    final isSelected = effect == widget.selected;
    // This effect's rendered sample, when it has landed.
    final path = _paths[effect];
    return InkWell(
      // A key so tests can address one effect's tile directly.
      key: ValueKey<String>('title-effect-${effect.name}'),
      // No tap at all while disabled (a bent title) — the
      // panel's printed line under the row says why.
      onTap: widget.enabled ? () => widget.onSelected(effect) : null,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color:
              isSelected ? accent.withValues(alpha: 0.25) : Colors.white10,
          border: Border.all(
            color: isSelected ? accent : Colors.white24,
            width: isSelected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          children: [
            // The sample picture, in a slot that takes whatever
            // height the tile leaves it (as in the Styles tiles,
            // a fixed slot would overflow on narrow screens).
            Expanded(
              child: path != null
                  ? Image.file(
                      File(path),
                      fit: BoxFit.contain,
                      // A sample that cannot decode shows the
                      // stand-in instead of an error box.
                      errorBuilder: (_, _, _) => _standIn(),
                    )
                  : _standIn(),
            ),
            const SizedBox(height: 2),
            // The effect's name under its sample.
            Text(
              effect.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  // The stand-in shown while a sample renders (and if it fails):
  // the sample word as plain bold text — the tile is never blank.
  Widget _standIn() {
    return const Center(
      child: Text(
        'Title',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontWeight: FontWeight.bold),
      ),
    );
  }
}

// The Text panel's style choices as LIVE preview chips: one chip
// per title style, each showing a small sample of the title — the
// words being edited, or "Title" while the field is empty —
// rendered by the title PNG renderer in that style and the
// currently chosen colour. The samples re-render whenever the
// words or the colour change, so what the chip shows is what the
// export will draw. Until a sample lands (and if one fails), the
// chip shows the words as plain text — it is never blank, and
// tapping it works from the first moment.
class _TitleStylePreviews extends StatefulWidget {
  const _TitleStylePreviews({
    required this.renderer,
    required this.sampleText,
    required this.color,
    this.customArgb,
    required this.letterSpacing,
    required this.allCaps,
    required this.selected,
    required this.onSelected,
  });

  // The PNG renderer the export itself uses.
  final TitlePngRenderer renderer;

  // The words to sample (the title's words, or "Title").
  final String sampleText;

  // The title colour the samples are drawn in.
  final TitleColor color;

  // The title's custom My Brand colour, when one is chosen: the
  // samples draw with it, like the export does (it wins over
  // [color] — see TitleSettings.effectiveArgb). Null = the
  // built-in colour alone, as before My Brand existed.
  final int? customArgb;

  // The title's letter spacing, drawn into every sample so the
  // chips show the tracking the export will use.
  final double letterSpacing;

  // The title's ALL CAPS choice, drawn into every sample the
  // same way.
  final bool allCaps;

  // The style currently stored on the project (outlined chip).
  final TitleStyle selected;

  // Tapping a chip chooses its style.
  final ValueChanged<TitleStyle> onSelected;

  @override
  State<_TitleStylePreviews> createState() => _TitleStylePreviewsState();
}

class _TitleStylePreviewsState extends State<_TitleStylePreviews> {
  // The rendered sample PNG path per style (absent = still
  // rendering, or the render failed and the text stand-in stays).
  final Map<TitleStyle, String> _paths = {};

  // The render inputs the current samples belong to: the words,
  // the colour, the letter spacing and the capitals choice. A
  // change in any re-renders every chip.
  String _renderKey = '';

  // The identity of one round of renders.
  String get _key => '${widget.sampleText}|${widget.color.name}'
      '|${widget.customArgb}|${widget.letterSpacing}|${widget.allCaps}';

  @override
  void initState() {
    super.initState();
    // Render the first round of samples right away.
    _render();
  }

  @override
  void didUpdateWidget(_TitleStylePreviews oldWidget) {
    super.didUpdateWidget(oldWidget);
    // New words or a new colour: the samples on show are stale.
    if (_key != _renderKey) _render();
  }

  // Renders one sample per style at a small width, each into its
  // own temp file, swapping them in as they land.
  void _render() {
    // Remember which inputs this round answers for.
    final key = _key;
    _renderKey = key;
    // The old round's samples no longer apply.
    _paths.clear();
    for (final style in TitleStyle.values) {
      widget.renderer
          .render(
        settings: TitleSettings(
          text: widget.sampleText,
          color: widget.color,
          customArgb: widget.customArgb,
          style: style,
          size: TitleSize.medium,
          letterSpacing: widget.letterSpacing,
          allCaps: widget.allCaps,
        ),
        exportWidth: 360,
        // One file per style + inputs, so the four renders of a
        // round never overwrite each other. (The inputs' hash only
        // needs to separate rounds within a session.)
        outputPath: '${Directory.systemTemp.path}'
            '/editor_stylechip_${style.name}_${key.hashCode}.png',
      )
          .then((path) {
        // A newer round (or a disposed panel) makes this stale.
        if (!mounted || _renderKey != key) return;
        setState(() => _paths[style] = path);
      }).catchError((Object _) {
        // A failed sample just leaves the text stand-in in place.
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // The theme accent, used to outline the chosen style's chip.
    final accent = Theme.of(context).colorScheme.primary;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final style in TitleStyle.values) ...[
          // A gap between neighbouring chips.
          if (style != TitleStyle.values.first)
            const SizedBox(width: 8),
          // One chip per style, sharing the row evenly.
          Expanded(child: _chip(style, accent)),
        ],
      ],
    );
  }

  // One style's chip: its rendered sample (or the text stand-in)
  // over the style's name, outlined in the accent while chosen.
  Widget _chip(TitleStyle style, Color accent) {
    // True when this style is the project's chosen one.
    final isSelected = style == widget.selected;
    // This style's rendered sample, when it has landed.
    final path = _paths[style];
    return InkWell(
      onTap: () => widget.onSelected(style),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color:
              isSelected ? accent.withValues(alpha: 0.25) : Colors.white10,
          border: Border.all(
            color: isSelected ? accent : Colors.white24,
            width: isSelected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          children: [
            // The sample picture, in a fixed-height slot so the
            // chips line up whatever the style's canvas height.
            SizedBox(
              height: 34,
              child: path != null
                  ? Image.file(
                      File(path),
                      fit: BoxFit.contain,
                      // A sample that cannot decode shows the
                      // stand-in instead of an error box.
                      errorBuilder: (_, _, _) => _standIn(),
                    )
                  : _standIn(),
            ),
            const SizedBox(height: 2),
            // The style's name under its sample.
            Text(style.label, style: const TextStyle(fontSize: 11)),
          ],
        ),
      ),
    );
  }

  // The stand-in shown while a sample renders (and if it fails):
  // the sample words as plain bold text — the chip is never blank.
  // It honours the capitals choice, like the renders do.
  Widget _standIn() {
    return Center(
      child: Text(
        widget.allCaps ? widget.sampleText.toUpperCase() : widget.sampleText,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
    );
  }
}

// The Text panel's Animation choices as preview chips, in the
// style chips' grammar: one chip per entrance animation, each
// showing a small sample of the title rendered by the title PNG
// renderer (in the title's current style and colour), the
// animation's name under it, and the accent outline on the chosen
// one. A still picture cannot show motion, so the samples show the
// title as the animation LEAVES it — full words for None / Rise /
// Fade — except Typewriter, whose sample is the title caught
// half-typed (the first half of its characters), which is the one
// still that says what the animation does. The samples re-render
// whenever the words, the colour or the style change. Until a
// sample lands (and if one fails), the chip shows the words as
// plain text — never blank, tappable from the first moment.
class _TitleAnimationPreviews extends StatefulWidget {
  const _TitleAnimationPreviews({
    required this.renderer,
    required this.sampleText,
    required this.color,
    this.customArgb,
    required this.style,
    required this.letterSpacing,
    required this.allCaps,
    required this.selected,
    required this.onSelected,
  });

  // The PNG renderer the export itself uses.
  final TitlePngRenderer renderer;

  // The words to sample (the title's words, or "Title").
  final String sampleText;

  // The title colour the samples are drawn in.
  final TitleColor color;

  // The title's custom My Brand colour, when one is chosen: the
  // samples draw with it, like the export does. Null = the
  // built-in colour alone.
  final int? customArgb;

  // The title style the samples are drawn in.
  final TitleStyle style;

  // The title's letter spacing, drawn into every sample so the
  // chips show the tracking the export will use.
  final double letterSpacing;

  // The title's ALL CAPS choice, drawn into every sample the
  // same way.
  final bool allCaps;

  // The animation currently stored on the project (outlined chip).
  final TitleAnimation selected;

  // Tapping a chip chooses its animation.
  final ValueChanged<TitleAnimation> onSelected;

  @override
  State<_TitleAnimationPreviews> createState() =>
      _TitleAnimationPreviewsState();
}

class _TitleAnimationPreviewsState extends State<_TitleAnimationPreviews> {
  // The rendered sample PNG path per animation (absent = still
  // rendering, or the render failed and the text stand-in stays).
  final Map<TitleAnimation, String> _paths = {};

  // The render inputs the current samples belong to: the words,
  // the colour, the style, the letter spacing and the capitals
  // choice. A change in any re-renders every chip.
  String _renderKey = '';

  // The identity of one round of renders.
  String get _key => '${widget.sampleText}|${widget.color.name}'
      '|${widget.customArgb}|${widget.style.name}'
      '|${widget.letterSpacing}|${widget.allCaps}';

  // The words one animation's sample shows: the full words, except
  // Typewriter's half-typed prefix (half the characters, rounded
  // up, at least one).
  String _sampleFor(TitleAnimation animation) {
    if (animation != TitleAnimation.typewriter) return widget.sampleText;
    // The title's growing prefixes, from the model.
    final prefixes =
        TitleSettings(text: widget.sampleText).typewriterPrefixes;
    if (prefixes.isEmpty) return widget.sampleText;
    // The middle prefix: index half the count, rounded up, minus 1.
    return prefixes[(prefixes.length / 2).ceil() - 1];
  }

  @override
  void initState() {
    super.initState();
    // Render the first round of samples right away.
    _render();
  }

  @override
  void didUpdateWidget(_TitleAnimationPreviews oldWidget) {
    super.didUpdateWidget(oldWidget);
    // New words, colour or style: the samples on show are stale.
    if (_key != _renderKey) _render();
  }

  // Renders one sample per animation at a small width, each into
  // its own temp file, swapping them in as they land.
  void _render() {
    // Remember which inputs this round answers for.
    final key = _key;
    _renderKey = key;
    // The old round's samples no longer apply.
    _paths.clear();
    for (final animation in TitleAnimation.values) {
      widget.renderer
          .render(
        settings: TitleSettings(
          text: _sampleFor(animation),
          color: widget.color,
          customArgb: widget.customArgb,
          style: widget.style,
          size: TitleSize.medium,
          letterSpacing: widget.letterSpacing,
          allCaps: widget.allCaps,
        ),
        exportWidth: 360,
        // One file per animation + inputs, so the four renders of
        // a round never overwrite each other.
        outputPath: '${Directory.systemTemp.path}'
            '/editor_animchip_${animation.name}_${key.hashCode}.png',
      )
          .then((path) {
        // A newer round (or a disposed panel) makes this stale.
        if (!mounted || _renderKey != key) return;
        setState(() => _paths[animation] = path);
      }).catchError((Object _) {
        // A failed sample just leaves the text stand-in in place.
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // The theme accent, used to outline the chosen chip.
    final accent = Theme.of(context).colorScheme.primary;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final animation in TitleAnimation.values) ...[
          // A gap between neighbouring chips.
          if (animation != TitleAnimation.values.first)
            const SizedBox(width: 8),
          // One chip per animation, sharing the row evenly.
          Expanded(child: _chip(animation, accent)),
        ],
      ],
    );
  }

  // One animation's chip: its rendered sample (or the text
  // stand-in) over the animation's name, outlined in the accent
  // while chosen.
  Widget _chip(TitleAnimation animation, Color accent) {
    // True when this animation is the project's chosen one.
    final isSelected = animation == widget.selected;
    // This animation's rendered sample, when it has landed.
    final path = _paths[animation];
    return InkWell(
      onTap: () => widget.onSelected(animation),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color:
              isSelected ? accent.withValues(alpha: 0.25) : Colors.white10,
          border: Border.all(
            color: isSelected ? accent : Colors.white24,
            width: isSelected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          children: [
            // The sample picture, in a fixed-height slot so the
            // chips line up whatever the sample's canvas height.
            SizedBox(
              height: 34,
              child: path != null
                  ? Image.file(
                      File(path),
                      fit: BoxFit.contain,
                      // A sample that cannot decode shows the
                      // stand-in instead of an error box.
                      errorBuilder: (_, _, _) => _standIn(animation),
                    )
                  : _standIn(animation),
            ),
            const SizedBox(height: 2),
            // The animation's name under its sample.
            Text(animation.label, style: const TextStyle(fontSize: 11)),
          ],
        ),
      ),
    );
  }

  // The stand-in shown while a sample renders (and if it fails):
  // the animation's sample words as plain bold text. It honours
  // the capitals choice, like the renders do.
  Widget _standIn(TitleAnimation animation) {
    // The sample words, in capitals when the choice is on.
    final words = _sampleFor(animation);
    return Center(
      child: Text(
        widget.allCaps ? words.toUpperCase() : words,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
    );
  }
}

// One saved setup's row in the Filters panel's My Setups
// shelf (wave 51): the setup's name over its one-line summary
// of what is inside, in a rounded box in the shelf family's
// shape (the _libraryCard border language: the accent marks
// nothing here — a row is not "selected", it is a door), with
// a rename pencil and a delete ✕ at the right. Tapping the
// row applies the setup; the two buttons are their own
// targets and never fall through to the apply.
class _SetupRow extends StatelessWidget {
  // The saved setup this row shows.
  final SavedSetup setup;

  // The row's place on the shelf: the buttons' keys carry it
  // (two setups may share a name, so a name can never key a
  // button — the my-look-$i habit).
  final int index;

  // Applies the setup to the project (the row's tap).
  final VoidCallback onTap;

  // Opens the rename dialog for this setup.
  final VoidCallback onRename;

  // Opens the delete confirm for this setup.
  final VoidCallback onDelete;

  const _SetupRow({
    super.key,
    required this.setup,
    required this.index,
    required this.onTap,
    required this.onRename,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      // Air between one row and the next.
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          decoration: BoxDecoration(
            // The shelf family's neutral fill and hairline.
            color: Colors.white10,
            border: Border.all(color: Colors.white24),
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          child: Row(
            children: [
              // The name over the summary, taking the row's
              // left side.
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // The setup's name, in the user's own words.
                    Text(
                      setup.name,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    // What is inside, in one quiet line.
                    Text(
                      setup.summary,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.white70,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              // Rename: the pencil opens the name dialog.
              IconButton(
                // The row's index rides the key, so tests can
                // address this very setup's button.
                key: ValueKey<String>('my-setup-rename-$index'),
                icon: const Icon(Icons.edit_outlined, size: 18),
                tooltip: 'Rename',
                visualDensity: VisualDensity.compact,
                onPressed: onRename,
              ),
              // Delete: the ✕ opens the confirm dialog.
              IconButton(
                key: ValueKey<String>('my-setup-delete-$index'),
                icon: const Icon(Icons.close, size: 18),
                tooltip: 'Delete',
                visualDensity: VisualDensity.compact,
                onPressed: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// One saved look's tile in the Filters panel's My Looks shelf:
// the preset tiles' own shape — a live preview of the selected
// clip graded by the LOOK's recipe (through the same preview
// service and cache), the look's name in a bar at the bottom,
// a small ✕ at the top-right that opens the delete confirm
// (a long-press does the same), and a small share button at the
// top-left that sends the look out as a file (wave 35 — the ✕'s
// own pattern, mirrored). Stateful for the same reason the
// preset and LUT tiles are: the preview render is an async
// answer, asked once per (clip, trim, look) and guarded against
// stale answers by a load key.
class _MyLookTile extends StatefulWidget {
  // The saved look this tile shows.
  final SavedLook look;

  // The clip the preview is taken from (the panel's selection).
  final Clip? clip;

  // The preview service (a fake in tests).
  final FilterPreviewService previews;

  // The project's active fix chain, when a fix is on: the tile
  // then previews the look ON the fixed picture. Null = no fix —
  // the tile asks with the look's own chain, as always.
  final String? chainPrefix;

  // A tag naming the fix (folded into the ask key and the cache
  // key), so a changed fix re-renders the tile. Empty with no
  // fix.
  final String previewTag;

  // Whether this look's recipe is exactly the project's current
  // look (the selected outline, like the preset tiles).
  final bool selected;

  // The outline colour when selected.
  final Color accent;

  // Tapping the tile: apply the look.
  final VoidCallback onTap;

  // The ✕ or a long-press: the delete confirm.
  final VoidCallback onDelete;

  // The share button: send this look out as a look file.
  final VoidCallback onShare;

  const _MyLookTile({
    super.key,
    required this.look,
    required this.clip,
    required this.previews,
    required this.selected,
    required this.accent,
    required this.onTap,
    required this.onDelete,
    required this.onShare,
    this.chainPrefix,
    this.previewTag = '',
  });

  @override
  State<_MyLookTile> createState() => _MyLookTileState();
}

class _MyLookTileState extends State<_MyLookTile> {
  // The rendered preview frame, once the service answers.
  File? _preview;

  // What the current preview was asked for — the clip, its trim
  // window, and the look's cache key. A changed key restarts the
  // ask; an answer for an old key is ignored.
  String? _loadKey;

  @override
  void initState() {
    super.initState();
    // Ask for the first preview.
    _ensurePreview();
  }

  @override
  void didUpdateWidget(_MyLookTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new clip, trim or look under this tile re-asks.
    _ensurePreview();
  }

  // Asks the preview service for this tile's frame when the ask
  // key has changed since the last ask. The look's own chain is
  // the grade (its full recipe — preset or LUT, intensity,
  // Character, adjustments); a look with no chain (saved before
  // this wave could not exist — the save button is off for a
  // neutral grade — but a hand-edited save could hold one) shows
  // the plain name tile instead of asking.
  void _ensurePreview() {
    // The clip to preview from (no clip: no ask at all).
    final clip = widget.clip;
    if (clip == null) return;
    // The look's grade chain (null: nothing to render).
    final lookChain = widget.look.filter.ffmpegChain;
    if (lookChain == null) return;
    // The chain actually previewed: while a fix is on, the fix
    // rides ahead of the look (the export's own order), and the
    // cache key gains the fix's tag so the unfixed render is
    // never reused.
    final prefix = widget.chainPrefix;
    final chain = prefix != null ? '$prefix,$lookChain' : lookChain;
    final cacheKey = prefix != null
        ? '${savedLookCacheKey(widget.look)}_fix${widget.previewTag}'
        : savedLookCacheKey(widget.look);
    // This ask's identity.
    final key =
        '${clip.id}|${clip.trimStart.inMicroseconds}|'
        '${clip.trimEnd.inMicroseconds}|'
        '$cacheKey';
    if (key == _loadKey) return;
    _loadKey = key;
    // Ask, then keep the answer only if it is still this tile's
    // current ask and the tile is still on screen.
    widget.previews.previewForChain(clip, chain, cacheKey).then((file) {
      if (!mounted || _loadKey != key) return;
      setState(() => _preview = file);
    });
  }

  @override
  Widget build(BuildContext context) {
    // The frame, when the service has answered.
    final preview = _preview;
    return InkWell(
      onTap: widget.onTap,
      // A long-press is the tile's second delete door (the ✕ is
      // the first), for fingers that miss small buttons.
      onLongPress: widget.onDelete,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          // The outline the preset tiles wear: accent when this
          // look is the current one, a faint line otherwise.
          border: Border.all(
            color: widget.selected ? widget.accent : AppColors.divider,
            width: widget.selected ? 2 : 1,
          ),
        ),
        // Clip the preview and the name bar to the tile's corners.
        child: ClipRRect(
          borderRadius: BorderRadius.circular(13),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // The graded frame (or the plain tile until it lands).
              if (preview != null)
                Image.file(
                  preview,
                  fit: BoxFit.cover,
                  // A preview file that vanished since it was made
                  // shows the plain tile, never an error box.
                  errorBuilder: (context, error, stackTrace) =>
                      const ColoredBox(color: Colors.black26),
                )
              else
                const ColoredBox(color: Colors.black26),
              // The name bar along the bottom, over a gradient
              // scrim so it reads on any frame.
              Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0),
                        Colors.black.withValues(alpha: 0.72),
                      ],
                    ),
                  ),
                  padding:
                      const EdgeInsets.fromLTRB(4, 10, 4, 3),
                  child: Text(
                    widget.look.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style:
                        const TextStyle(fontSize: 11, color: Colors.white),
                  ),
                ),
              ),
              // The share button: small, top-left — the delete
              // ✕'s twin across the tile (same disc, same size),
              // so the two never crowd each other.
              Positioned(
                top: 2,
                left: 2,
                child: IconButton(
                  key: ValueKey<String>(
                      'share-my-look-${widget.look.name}'),
                  // The button stays compact inside the tile.
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                  padding: EdgeInsets.zero,
                  iconSize: 15,
                  style: IconButton.styleFrom(
                    backgroundColor:
                        Colors.black.withValues(alpha: 0.55),
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.share),
                  onPressed: widget.onShare,
                ),
              ),
              // The delete ✕: small, top-right, over its own dark
              // disc so it reads on any frame.
              Positioned(
                top: 2,
                right: 2,
                child: IconButton(
                  key: ValueKey<String>(
                      'delete-my-look-${widget.look.name}'),
                  // The button stays compact inside the tile.
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                  padding: EdgeInsets.zero,
                  iconSize: 15,
                  style: IconButton.styleFrom(
                    backgroundColor:
                        Colors.black.withValues(alpha: 0.55),
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.close),
                  onPressed: widget.onDelete,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// The "Save this look" name dialog: one field, prefilled with the
// suggested "My Look N". Its own StatefulWidget so the text
// controller is born and disposed with the dialog (the app
// shell's rename dialog learned that lesson: a controller in a
// dialog builder outlives its field and breaks the next dialog).
class _NameLookDialog extends StatefulWidget {
  // The name the field starts with ("My Look N").
  final String suggestedName;

  const _NameLookDialog({required this.suggestedName});

  @override
  State<_NameLookDialog> createState() => _NameLookDialogState();
}

class _NameLookDialogState extends State<_NameLookDialog> {
  // The field's controller, born with the suggested name in it.
  late final TextEditingController _controller =
      TextEditingController(text: widget.suggestedName);

  @override
  void dispose() {
    // The dialog is fully gone when this runs — safe to dispose.
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Save this look'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Look name'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          // Save hands the typed name back to the caller (a blank
          // name keeps the suggestion — the caller decides).
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

// The My Setups name dialog (wave 51): one field, prefilled
// with the suggested "Setup N" for a save or the current name
// for a rename — one dialog for both, told apart by its title
// and action words. Its own StatefulWidget so the text
// controller is born and disposed with the dialog (the
// _NameLookDialog lesson).
class _SetupNameDialog extends StatefulWidget {
  // The dialog's title ("Save this setup" / "Rename setup").
  final String title;

  // The name the field starts with.
  final String initialName;

  // The confirm button's words ("Save" / "Rename").
  final String actionLabel;

  const _SetupNameDialog({
    required this.title,
    required this.initialName,
    required this.actionLabel,
  });

  @override
  State<_SetupNameDialog> createState() => _SetupNameDialogState();
}

class _SetupNameDialogState extends State<_SetupNameDialog> {
  // The field's controller, born with the starting name in it.
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    // The dialog is fully gone when this runs — safe to dispose.
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Setup name'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          // The action hands the typed name back to the caller
          // (a blank name keeps the suggestion or the old name
          // — the caller decides).
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(widget.actionLabel),
        ),
      ],
    );
  }
}

// The "Save current as preset" dialog (wave 27): two fields —
// the preset's name (prefilled with the suggested "My Preset
// N") and its file-name pattern (prefilled with the default
// pattern) — and, under the pattern field, one warning line
// per "{...}" word the renderer does not know, updated as the
// user types: an unknown word is not an error (it stays in the
// file name as-is), but the user is told before the preset is
// kept, never surprised by it in the Gallery afterwards.
// Its own StatefulWidget so both controllers are born and
// disposed with the dialog (the name-dialog lesson above).
class _SaveExportPresetDialog extends StatefulWidget {
  // The name the name field starts with ("My Preset N").
  final String suggestedName;

  const _SaveExportPresetDialog({required this.suggestedName});

  @override
  State<_SaveExportPresetDialog> createState() =>
      _SaveExportPresetDialogState();
}

class _SaveExportPresetDialogState extends State<_SaveExportPresetDialog> {
  // The name field's controller, born with the suggested name.
  late final TextEditingController _nameController =
      TextEditingController(text: widget.suggestedName);

  // The pattern field's controller, born with the default
  // pattern in it.
  late final TextEditingController _patternController =
      TextEditingController(
    text: ExportPreset.defaultFilenamePattern,
  );

  @override
  void dispose() {
    // The dialog is fully gone when this runs — safe to dispose.
    _nameController.dispose();
    _patternController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The pattern as it stands, and the words in it the
    // renderer does not know (recomputed on every keystroke —
    // the field's onChanged below rebuilds the dialog).
    final pattern = _patternController.text;
    final unknown = unknownExportTokens(pattern);
    return AlertDialog(
      title: const Text('Save as preset'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The preset's name.
          TextField(
            controller: _nameController,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Preset name'),
          ),
          const SizedBox(height: 12),
          // The file-name pattern.
          TextField(
            // A key so tests can address this field directly.
            key: const ValueKey<String>('preset-pattern-field'),
            controller: _patternController,
            decoration: const InputDecoration(
              labelText: 'File name pattern',
            ),
            // Typing re-runs the unknown-word check below.
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          // The words the pattern MAY use, in plain words.
          const Text(
            'Words in braces you can use: {project}, {date}, '
            '{time}, {preset}, {kind}.',
            style: TextStyle(fontSize: 12),
          ),
          // One warning per unknown word, exactly as promised:
          // the word stays in the name as-is.
          for (final token in unknown) ...[
            const SizedBox(height: 4),
            Text(
              'Unknown word in braces: $token — it will stay in '
              'the name as-is.',
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          // Save hands both fields back to the caller (blank
          // fields keep their suggestions — the caller decides).
          onPressed: () => Navigator.of(context).pop(
            (name: _nameController.text, pattern: _patternController.text),
          ),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

// The caption line editor dialog (the Captions panel's line
// rows and "Add line" open it): the line's words in a text
// field, and its start and end as sliders bounded by the
// project's length, each with its clock readout. The dialog
// holds LOCAL state only — Save hands the edited line back to
// the caller, which stores it (one undo step); Cancel hands
// back nothing and the stored line is untouched (the
// _SaveExportPresetDialog habit: its controllers live and die
// with the dialog).
class _CaptionLineDialog extends StatefulWidget {
  // The line as stored — the dialog's starting point.
  final CaptionLine initial;

  // The project's length in seconds: the sliders' outer bound.
  final double totalSeconds;

  const _CaptionLineDialog({
    required this.initial,
    required this.totalSeconds,
  });

  @override
  State<_CaptionLineDialog> createState() => _CaptionLineDialogState();
}

class _CaptionLineDialogState extends State<_CaptionLineDialog> {
  // The words field's controller, born with the line's words.
  late final TextEditingController _textController =
      TextEditingController(text: widget.initial.text);

  // The window being edited, in seconds — local until Save.
  late double _start = widget.initial.startSeconds;
  late double _end = widget.initial.endSeconds;

  // The sliders' outer bound: the project's length, or — for a
  // project with no measurable length (no clips yet) — just
  // past the line's own end, so the sliders always have room
  // to move (the panels' nominal-max habit).
  double get _bound {
    // The further of the project's end and the line's end.
    final furthest =
        widget.totalSeconds > _end ? widget.totalSeconds : _end;
    // Never a zero-width slider.
    return furthest > 0 ? furthest : 2;
  }

  @override
  void dispose() {
    // The dialog is fully gone when this runs — safe to dispose.
    _textController.dispose();
    super.dispose();
  }

  // One moment as clock text (the panel rows' shape).
  String _clock(double seconds) => formatClock(
        Duration(milliseconds: (seconds * 1000).round()),
      );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Caption line'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The words. A fresh line (Add line) starts empty and
          // focused, so typing begins at once.
          TextField(
            // A key so tests can address this field directly.
            key: const ValueKey<String>('caption-edit-text'),
            controller: _textController,
            autofocus: widget.initial.text.isEmpty,
            decoration: const InputDecoration(
              labelText: 'Words',
              hintText: 'What is said',
            ),
          ),
          const SizedBox(height: 16),
          // The start slider, with its clock readout.
          Row(
            children: [
              const SizedBox(width: 44, child: Text('Start')),
              Expanded(child: Text(_clock(_start))),
            ],
          ),
          Slider(
            // A key so tests can address this slider.
            key: const ValueKey<String>('caption-edit-start'),
            value: _start.clamp(0, _bound),
            min: 0,
            max: _bound,
            onChanged: (value) => setState(() {
              _start = value;
              // The end never sits before the start: it rides
              // along when the start passes it.
              if (_end < _start) _end = _start;
            }),
          ),
          // The end slider, with its clock readout.
          Row(
            children: [
              const SizedBox(width: 44, child: Text('End')),
              Expanded(child: Text(_clock(_end))),
            ],
          ),
          Slider(
            // A key so tests can address this slider.
            key: const ValueKey<String>('caption-edit-end'),
            value: _end.clamp(0, _bound),
            min: 0,
            max: _bound,
            onChanged: (value) => setState(() {
              _end = value;
              // The start never sits after the end: it rides
              // back when the end passes it.
              if (_start > _end) _start = _end;
            }),
          ),
          // The stay this leaves, in plain print — a line
          // shorter than the model's shortest stay is pinned to
          // it when stored (see CaptionLine.clamped).
          Text(
            'Shows for ${_clock(_end - _start)}',
            style: const TextStyle(fontSize: 12),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          // Save hands the edited line back to the caller,
          // pinned by the model's own rule on the way (an end
          // a blink past the start becomes the shortest stay).
          onPressed: () => Navigator.of(context).pop(
            CaptionLine(
              startSeconds: _start,
              endSeconds: _end,
              text: _textController.text,
            ).clamped(),
          ),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

// _CustomMoveSection — the "Make my own" key editor under a
// Movement section (wave 37), shared by the Text, Sticker
// and Overlay panels: the named Moves write a whole track
// in one tap; this section lets the user build the track
// key by key instead.
//
// The shape: one button. With no custom track on the item it
// reads "Make my own move" and seeds a custom track from the
// item's position as it stands (two keys, the window's start
// and end, both resting at that position — a still to edit,
// never a blank void). While a custom track is on, the section
// prints "Your own move — N keys." and lists the keys in time
// order — each row names the key's moment, place, easing and
// size, opens the key editor on tap, and carries a delete
// button (offered only while more than one key remains: a
// track keeps at least one key, and one key is a valid still).
// "Add a key" opens the same editor on a fresh key. The button
// now reads "Edit my move" and folds the key list away and
// back. Every change — seed, add, edit, delete — lands through
// the panel's own setter as ONE undo step; picking a named
// Move replaces the track wholesale, which folds this section
// back to its seed button on its own.
class _CustomMoveSection extends StatefulWidget {
  // The widget-key prefix ('title', 'sticker' or 'overlay'),
  // so the panels' controls never collide.
  final String prefix;

  // The item's current track (null = no movement at all).
  final MotionTrack? motion;

  // The item's resting position — the seed's place, and a fresh
  // key's starting place.
  final TitlePosition position;

  // The item's resting CENTRE, when the item does not rest
  // on the title's position shelf (the overlay — wave 52:
  // its centre is its spot's shelf point or its free place,
  // an arbitrary point of the frame). When given, it — not
  // [position] — seeds the custom track and centres a fresh
  // key; [position] is then not consulted at all.
  final ({double x, double y})? restCentre;

  // The item's timing window in seconds — the seed's span and
  // the key editor's time bound.
  final double windowSeconds;

  // Lands a whole new track on the item (the panel's setter:
  // one call, one undo step).
  final ValueChanged<MotionTrack> onApply;

  const _CustomMoveSection({
    super.key,
    required this.prefix,
    required this.motion,
    required this.position,
    this.restCentre,
    required this.windowSeconds,
    required this.onApply,
  });

  @override
  State<_CustomMoveSection> createState() => _CustomMoveSectionState();
}

class _CustomMoveSectionState extends State<_CustomMoveSection> {
  // Whether the key list is open under the button. Starts
  // open: seeding a move should SHOW the keys it just made.
  bool _expanded = true;

  // True while the item carries a hand-built track.
  bool get _customOn => widget.motion?.custom ?? false;

  // The centre a seed or a fresh key rests at: the override
  // centre when one is handed in (the overlay), else the
  // position's own centre on the shared shelf.
  ({double x, double y}) get _restCentre =>
      widget.restCentre ?? titlePositionCentre(widget.position);

  // The track's keys in TIME order, each paired with its index
  // in the stored list: the rows display in time order, but an
  // edit or a delete must land on the stored key it names.
  List<(int, MotionKey)> get _sortedKeys {
    // No track: no rows.
    final track = widget.motion;
    if (track == null) return const [];
    // Every stored key with its stored index attached.
    final entries = <(int, MotionKey)>[
      for (var i = 0; i < track.keys.length; i++) (i, track.keys[i]),
    ];
    entries.sort((a, b) => a.$2.t.compareTo(b.$2.t));
    return entries;
  }

  // Applies [keys] as the item's custom track: sorted into
  // time order (the model's stored habit), flagged custom, one
  // onApply — one undo step in the state.
  void _applyKeys(List<MotionKey> keys) {
    // The keys in time order, whatever order the edit made.
    final sorted = [...keys]..sort((a, b) => a.t.compareTo(b.t));
    widget.onApply(MotionTrack(keys: sorted, custom: true));
  }

  // "Make my own move": seed a still custom track from the
  // item's resting centre and open the key list on it.
  void _seed() {
    widget.onApply(
      customMoveSeedAtCentre(
        centreX: _restCentre.x,
        centreY: _restCentre.y,
        windowSeconds: widget.windowSeconds,
      ),
    );
    // The fresh keys show at once.
    setState(() => _expanded = true);
  }

  // Opens the key editor on [initial] — an existing key when
  // [storedIndex] is given, a fresh one when it is null — and
  // lands the saved key as one undo step. A cancelled editor
  // changes nothing and spends no undo step.
  Future<void> _editKey(MotionKey initial, int? storedIndex) async {
    // The track as it stands: the dialog is modal, so it
    // cannot change underneath the editor.
    final track = widget.motion;
    if (track == null) return;
    // The editor, over the panel.
    final saved = await showDialog<MotionKey>(
      context: context,
      builder: (context) => _MotionKeyDialog(
        initial: initial,
        windowSeconds: widget.windowSeconds,
        adding: storedIndex == null,
      ),
    );
    // Cancelled: nothing changes.
    if (saved == null) return;
    // The stored keys, with the saved one added or swapped in.
    final keys = [...track.keys];
    if (storedIndex == null) {
      keys.add(saved);
    } else {
      keys[storedIndex] = saved;
    }
    _applyKeys(keys);
  }

  // "Add a key": a fresh key at the window's middle, resting
  // at the item's own centre at full size — the middle is
  // clear of the seed's two end keys, so the new key lands
  // between them.
  void _addKey() {
    // The item's resting centre (a grid point for the title
    // and the sticker; the overlay's own centre for it).
    final centre = _restCentre;
    _editKey(
      MotionKey(
        t: widget.windowSeconds / 2,
        x: centre.x,
        y: centre.y,
        scale: 1,
      ),
      null,
    );
  }

  // Removes the key at [storedIndex] — offered only while more
  // than one key remains, so the track always keeps a key.
  void _deleteKey(int storedIndex) {
    // The stored keys minus the named one.
    final keys = [...widget.motion!.keys]..removeAt(storedIndex);
    _applyKeys(keys);
  }

  // One key's moment as the rows print it: seconds into the
  // window, one decimal ("0.0s", "4.5s", "10.0s").
  String _timeLabel(double t) => '${t.toStringAsFixed(1)}s';

  // One key's row: moment · place · easing · size, the whole
  // row opening the key editor, with a delete button of its
  // own while the track holds more than one key.
  Widget _keyRow(int row, (int, MotionKey) entry, bool canDelete) {
    // The stored index and the key it names.
    final storedIndex = entry.$1;
    final key = entry.$2;
    return InkWell(
      // A key so tests can address this row directly.
      key: ValueKey<String>('${widget.prefix}-custom-key-$row'),
      onTap: () => _editKey(key, storedIndex),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            // The key's facts, in words: its moment in the
            // window, the place it sits (named from the grid —
            // "Custom place" when it matches none), the easing
            // that carries the track from it, and its size.
            Expanded(
              child: Text(
                '${_timeLabel(key.t)} · '
                '${movePlaceName(key.x, key.y)} · '
                '${key.easing.label} · '
                '${(key.scale * 100).round()}%',
              ),
            ),
            // Delete: this key leaves the track. Withheld from
            // the last remaining key — a track keeps at least
            // one (a single key is a valid still).
            if (canDelete)
              IconButton(
                // A key so tests can address this delete.
                key: ValueKey<String>(
                  '${widget.prefix}-custom-key-delete-$row',
                ),
                icon: const Icon(Icons.close, size: 18),
                tooltip: 'Delete key',
                onPressed: () => _deleteKey(storedIndex),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The keys in display order (empty unless a track is on).
    final keys = _sortedKeys;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The one button: seeds a custom track — or, while one
        // is on, folds its key list away and back.
        OutlinedButton(
          // A key so tests can address the button directly.
          key: ValueKey<String>('${widget.prefix}-custom-move'),
          onPressed: _customOn
              ? () => setState(() => _expanded = !_expanded)
              : _seed,
          child: Text(_customOn ? 'Edit my move' : 'Make my own move'),
        ),
        // The custom state, while a hand-built track is on.
        if (_customOn) ...[
          const SizedBox(height: 6),
          // The state line, said in print: this move is the
          // user's own, and how many keys it holds.
          Text(
            keys.length == 1
                ? 'Your own move — 1 key.'
                : 'Your own move — ${keys.length} keys.',
            style: const TextStyle(fontSize: 12, color: Colors.white60),
          ),
          // The key list, while it is open.
          if (_expanded) ...[
            const SizedBox(height: 2),
            for (var row = 0; row < keys.length; row++)
              _keyRow(row, keys[row], keys.length > 1),
            const SizedBox(height: 2),
            // Add a key: the key editor on a fresh key.
            OutlinedButton(
              // A key so tests can address the button directly.
              key: ValueKey<String>('${widget.prefix}-custom-key-add'),
              onPressed: _addKey,
              child: const Text('Add a key'),
            ),
          ],
        ],
      ],
    );
  }
}

// _MotionKeyDialog — the editor for ONE key of a custom move
// (wave 37): its moment in the item's window, its place on the
// 3×3 grid, its size, and the easing that carries the track
// FROM it to the next key. The house dialog shape (the caption
// line editor's): local state until Save, Cancel walks away,
// Save hands the key back to the caller.
class _MotionKeyDialog extends StatefulWidget {
  // The key as stored — the dialog's starting point.
  final MotionKey initial;

  // The item's window length in seconds: the time slider's
  // outer bound.
  final double windowSeconds;

  // True when this key is being added (the dialog's title).
  final bool adding;

  const _MotionKeyDialog({
    required this.initial,
    required this.windowSeconds,
    required this.adding,
  });

  @override
  State<_MotionKeyDialog> createState() => _MotionKeyDialogState();
}

class _MotionKeyDialogState extends State<_MotionKeyDialog> {
  // The moment being edited, in seconds — local until Save.
  late double _t = widget.initial.t;

  // The place being edited — the grid point the key starts on:
  // its own point, or the NEAREST point when the key sits off
  // the grid (a hand-copied save): the dialog must open on some
  // place, and the nearest is the honest one.
  late MovePlace _place =
      nearestMovePlace(widget.initial.x, widget.initial.y);

  // The size being edited, as a multiplier of the item's chosen
  // size (1 = that size) — local until Save.
  late double _scale = widget.initial.scale;

  // The easing being edited: the segment FROM this key.
  late Easing _easing = widget.initial.easing;

  // The time slider's outer bound: the window's length, or —
  // for a key left past a since-shortened window — the key's
  // own moment, so the slider always has room to move (the
  // caption dialog's bound habit). Never zero-width.
  double get _bound {
    // The further of the window's end and the key's moment.
    final furthest = widget.windowSeconds > _t ? widget.windowSeconds : _t;
    // Never a zero-width slider.
    return furthest > 0 ? furthest : 2;
  }

  // The direction glyph for one grid place: the arrows point
  // where the place sits, the focus mark is the centre — the
  // overlay panel's glyph vocabulary.
  IconData _placeIcon(MovePlace place) {
    return switch (place) {
      MovePlace.topLeft => Icons.north_west,
      MovePlace.top => Icons.north,
      MovePlace.topRight => Icons.north_east,
      MovePlace.left => Icons.west,
      MovePlace.centre => Icons.center_focus_strong,
      MovePlace.right => Icons.east,
      MovePlace.bottomLeft => Icons.south_west,
      MovePlace.bottom => Icons.south,
      MovePlace.bottomRight => Icons.south_east,
    };
  }

  // One row of the place grid: three glyph segments in the
  // overlay panel's segmented shape. A row's button allows an
  // empty selection (the chosen place may live in another
  // row); the grid as a whole always has exactly one chosen.
  Widget _placeRow(List<MovePlace> places) {
    return SegmentedButton<MovePlace>(
      // A key so tests can address the grid row directly.
      key: ValueKey<String>('motion-key-place-row-${places.first.name}'),
      showSelectedIcon: false,
      emptySelectionAllowed: true,
      segments: [
        for (final place in places)
          ButtonSegment(
            value: place,
            icon: Icon(_placeIcon(place)),
            // The place's name, for screen readers and tests.
            tooltip: place.label,
          ),
      ],
      selected: places.contains(_place) ? {_place} : {},
      onSelectionChanged: (s) {
        // A tap on the already-chosen glyph empties the row —
        // the choice itself is kept (a key always has a place).
        if (s.isNotEmpty) setState(() => _place = s.first);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.adding ? 'Add a key' : 'Edit a key'),
      // The content scrolls: four controls tall, the dialog
      // must still fit a short screen (a small phone held
      // sideways) — the column rides a scroll view, the
      // actions stay pinned under it.
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The moment: a slider over the window, with its
            // readout in seconds.
            Row(
              children: [
                const SizedBox(width: 44, child: Text('Time')),
                Expanded(child: Text('${_t.toStringAsFixed(1)}s')),
              ],
            ),
            Slider(
              // A key so tests can address this slider directly.
              key: const ValueKey<String>('motion-key-time'),
              value: _t.clamp(0, _bound),
              min: 0,
              max: _bound,
              onChanged: (value) => setState(() => _t = value),
            ),
            const SizedBox(height: 8),
            // The place: named in words above its glyph grid, so
            // the choice is never a guess (the overlay panel's
            // pattern).
            Text('Place: ${_place.label}'),
            const SizedBox(height: 6),
            // The 3×3 grid, one segmented row per grid row.
            _placeRow(const [
              MovePlace.topLeft,
              MovePlace.top,
              MovePlace.topRight,
            ]),
            const SizedBox(height: 4),
            _placeRow(const [
              MovePlace.left,
              MovePlace.centre,
              MovePlace.right,
            ]),
            const SizedBox(height: 4),
            _placeRow(const [
              MovePlace.bottomLeft,
              MovePlace.bottom,
              MovePlace.bottomRight,
            ]),
            const SizedBox(height: 12),
            // The size: a slider from half to double, read out
            // as a percentage of the item's chosen size.
            Row(
              children: [
                const SizedBox(width: 44, child: Text('Size')),
                Expanded(child: Text('${(_scale * 100).round()}%')),
              ],
            ),
            Slider(
              // A key so tests can address this slider directly.
              key: const ValueKey<String>('motion-key-size'),
              value: _scale.clamp(0.5, 2.0),
              min: 0.5,
              max: 2.0,
              onChanged: (value) => setState(() => _scale = value),
            ),
            const SizedBox(height: 8),
            // The easing: the shelf's six curves as chips — the
            // chosen one shapes the segment FROM this key.
            const Text('Easing'),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final easing in Easing.values)
                  ChoiceChip(
                    // A key so tests can address one easing.
                    key: ValueKey<String>(
                      'motion-key-easing-${easing.name}',
                    ),
                    label: Text(easing.label),
                    selected: _easing == easing,
                    onSelected: (_) => setState(() => _easing = easing),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          // Save hands the edited key back to the caller: the
          // moment as slid, the grid place's own fractions, the
          // size and the easing.
          onPressed: () => Navigator.of(context).pop(
            MotionKey(
              t: _t,
              x: _place.x,
              y: _place.y,
              scale: _scale,
              easing: _easing,
            ),
          ),
          child: const Text('Save'),
        ),
      ],
    );
  }
}

// The Layout setup sheet (wave 67): the selected clip's
// frame with ONE facecam box standing on it — drag the box
// to move it, drag its corner handle to resize it — and the
// Make button that bakes the tall layout with the box where
// it stands. The sheet owns only the PLACING: the box starts
// from the clip's remembered box, and Apply hands the placed
// box to the screen's flow (which remembers it and bakes).
// A refused or failed bake keeps the sheet open with the
// reason standing in it, so the user can adjust and retry.
class _LayoutSetupSheet extends StatefulWidget {
  // Creates the sheet for [clip], drawing the box over
  // [frameFile] (the clip's first filmstrip frame; null =
  // a plain placeholder at the frame's shape) and calling
  // [onApply] with the placed box — which answers null when
  // the bake landed, or the failure's plain words.
  const _LayoutSetupSheet({
    required this.clip,
    required this.frameFile,
    required this.onApply,
  });

  // The clip being laid out (its remembered box starts the
  // placing; its frame shape sizes the stage).
  final Clip clip;

  // The frame picture the box stands over (see above).
  final File? frameFile;

  // The Apply hand-off (see above).
  final Future<String?> Function(FacecamBox box) onApply;

  @override
  State<_LayoutSetupSheet> createState() => _LayoutSetupSheetState();
}

// The sheet's state: the box as placed, the busy flag while
// a bake runs, and the last failure's words.
class _LayoutSetupSheetState extends State<_LayoutSetupSheet> {
  // The box as placed: starts at the clip's remembered box,
  // moves with the user's drags (pinned by FacecamBox
  // .clamped on every move, so it can never leave the frame).
  late FacecamBox _box = widget.clip.facecamBox;

  // True while a bake runs: the buttons rest and the Make
  // button says so.
  bool _busy = false;

  // The last bake's refusal/failure words, '' while none.
  String _error = '';

  // The stage's aspect: the clip's own frame shape, or a
  // 16:9 stage when the size was never probed (the bake
  // itself refuses an unknown size in its own words).
  double get _aspect =>
      widget.clip.sourceWidth > 0 && widget.clip.sourceHeight > 0
          ? widget.clip.sourceWidth / widget.clip.sourceHeight
          : 16 / 9;

  // Apply: hand the placed box to the screen's flow; close
  // when the bake landed, stand the reason when it did not.
  Future<void> _apply() async {
    setState(() {
      _busy = true;
      _error = '';
    });
    // The bake (the flow remembers the box, bakes, swaps).
    final error = await widget.onApply(_box);
    // The sheet may be gone by now.
    if (!mounted) return;
    if (error == null) {
      // Landed: the sheet's work is done.
      Navigator.of(context).pop();
      return;
    }
    // Refused or failed: stay open, reason standing.
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    // The ambient scheme: the error tone for the reason line.
    final scheme = Theme.of(context).colorScheme;
    // The box's colour: the PlayCut yellow — the layout is
    // the Clipper section's craft, and the box must read over
    // any frame.
    const boxColor = Color(0xFFFFD21F);
    return SafeArea(
      // A key so tests can find the very sheet.
      child: Padding(
        key: const ValueKey<String>('trim-layout-sheet'),
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The sheet's name.
            Text(
              'Layout',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            // What happens, in one tight line.
            const Text(
              'Drag the yellow box over the camera picture. '
              'The clip is re-made tall: camera on top, '
              'game below.',
            ),
            const SizedBox(height: 12),
            // The stage: the clip's frame at its own shape,
            // capped in height so the sheet stays a sheet on
            // a tall frame, with the box standing over it.
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 300),
                child: AspectRatio(
                  aspectRatio: _aspect,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      // The stage's pixel size: the fractions'
                      // base for every position below.
                      final stageW = constraints.maxWidth;
                      final stageH = constraints.maxHeight;
                      return Stack(
                        children: [
                          // The frame itself, or the plain
                          // placeholder when no frame could
                          // be extracted.
                          Positioned.fill(
                            child: widget.frameFile != null
                                ? Image.file(
                                    widget.frameFile!,
                                    fit: BoxFit.fill,
                                  )
                                : Container(
                                    color:
                                        scheme.surfaceContainerHighest,
                                    child: Icon(
                                      Icons.movie_outlined,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                          ),
                          // The facecam box: a yellow outline
                          // over a faint yellow wash, draggable
                          // by its body.
                          Positioned(
                            left: _box.x * stageW,
                            top: _box.y * stageH,
                            width: _box.w * stageW,
                            height: _box.h * stageH,
                            child: GestureDetector(
                              // A key so tests can drag the
                              // very box.
                              key: const ValueKey<String>(
                                  'trim-layout-box'),
                              onPanUpdate: _busy
                                  ? null
                                  : (details) {
                                      // Move: the drag's delta
                                      // as frame fractions,
                                      // pinned inside.
                                      setState(() {
                                        _box = _box
                                            .copyWith(
                                              x: _box.x +
                                                  details.delta.dx /
                                                      stageW,
                                              y: _box.y +
                                                  details.delta.dy /
                                                      stageH,
                                            )
                                            .clamped();
                                      });
                                    },
                              child: Container(
                                decoration: BoxDecoration(
                                  color:
                                      boxColor.withValues(alpha: 0.15),
                                  border: Border.all(
                                    color: boxColor,
                                    width: 2,
                                  ),
                                  borderRadius:
                                      BorderRadius.circular(6),
                                ),
                                child: const Center(
                                  child: Icon(
                                    Icons.videocam,
                                    color: boxColor,
                                    size: 20,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // The resize handle: a yellow disc at
                          // the box's bottom-right corner,
                          // draggable to grow/shrink the box.
                          Positioned(
                            left: (_box.x + _box.w) * stageW - 14,
                            top: (_box.y + _box.h) * stageH - 14,
                            width: 28,
                            height: 28,
                            child: GestureDetector(
                              // A key so tests can drag the
                              // very handle.
                              key: const ValueKey<String>(
                                  'trim-layout-box-handle'),
                              onPanUpdate: _busy
                                  ? null
                                  : (details) {
                                      // Resize: the drag's
                                      // delta grows the box's
                                      // far corner, pinned.
                                      setState(() {
                                        _box = _box
                                            .copyWith(
                                              w: _box.w +
                                                  details.delta.dx /
                                                      stageW,
                                              h: _box.h +
                                                  details.delta.dy /
                                                      stageH,
                                            )
                                            .clamped();
                                      });
                                    },
                              child: Container(
                                decoration: const BoxDecoration(
                                  color: boxColor,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.open_in_full,
                                  size: 14,
                                  color: Colors.black,
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            // The box's size, in plain percentages.
            Text(
              'Camera box: ${(_box.w * 100).round()}% wide, '
              '${(_box.h * 100).round()}% tall',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
            // The last failure's words, when a bake was refused.
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                _error,
                style: TextStyle(color: scheme.error),
              ),
            ],
            const SizedBox(height: 16),
            // The sheet's actions: rest, or bake.
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                // Rest: close, changing nothing.
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                // Bake: the tall layout with the box as placed.
                FilledButton.icon(
                  // A key so tests can press the very button.
                  key: const ValueKey<String>('trim-layout-apply'),
                  onPressed: _busy ? null : _apply,
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                          ),
                        )
                      : const Icon(Icons.view_agenda_outlined),
                  label: Text(_busy ? 'Making\u2026' : 'Make the layout'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// The Auto captions sheet (wave 68): the Captions panel's
// "Auto captions" button opens it over the editor. The user
// picks the clip's language, chooses whether the new cues
// replace the captions already there, and taps Start — the
// phone's own speech listener (the CaptionRecognizer seam)
// hears the selected clip's used window, and the heard cues
// are stored on the project as ordinary caption lines in
// the Clipper look (one undo step), ready to edit like any
// typed line. While listening, the sheet shows the progress
// and a Cancel that stops cleanly — existing captions are
// never touched by a listen that did not finish. The sheet
// answers the made cues' count on success (the screen
// announces it); every other way out answers nothing.
class _AutoCaptionsSheet extends StatefulWidget {
  // The editor's state: the sheet reads the selected clip
  // and the current captions from it, and stores the result
  // through it.
  final EditorState state;

  // The speech listener (the screen's seam — a fake in
  // tests, the phone's on-device recogniser in the app).
  final CaptionRecognizer recognizer;

  const _AutoCaptionsSheet({
    required this.state,
    required this.recognizer,
  });

  @override
  State<_AutoCaptionsSheet> createState() => _AutoCaptionsSheetState();
}

class _AutoCaptionsSheetState extends State<_AutoCaptionsSheet> {
  // The language to listen for (the sheet's picker —
  // English until the user picks another).
  CaptionLanguage _language = CaptionLanguage.english;

  // Whether the new cues replace the captions already
  // there (the sheet's switch — off until the user turns
  // it on: replacing is never the silent default).
  bool _replace = false;

  // True while a listen is running.
  bool _working = false;

  // The listen's progress, 0–1 (per finished chunk).
  double _progress = 0;

  // The last listen's failure, in plain words ('' = none).
  String _error = '';

  // True when the last listen ended by the user's Cancel —
  // shown as its own line, not as an error.
  bool _cancelled = false;

  @override
  void dispose() {
    // A sheet closed mid-listen (the back button) cancels
    // the listen: a result nobody is waiting for must not
    // land on the project behind the user's back.
    if (_working) widget.recognizer.cancel();
    super.dispose();
  }

  // Why the listening cannot run on the selected clip, in
  // plain words — or null when it can. The gates are the
  // Loud moments gates' family, for the same reasons: an
  // ignored clip has no timeline place for cues, a silent
  // clip has nothing to hear, a backwards clip's speech
  // runs the wrong way, and the window maps onto the
  // timeline only at plain 1x speed with no curve.
  String? get _gate {
    // The clip the sheet would listen to.
    final clip = widget.state.selectedClip;
    if (clip == null) return 'Select a clip on the timeline first.';
    if (clip.ignored) {
      return 'This clip is ignored — restore it in the Trim '
          'panel before making captions from it.';
    }
    if (!clip.hasAudio) return 'This clip has no sound to listen to.';
    if (clip.reversed) {
      return 'This clip plays backwards — turn Play backwards '
          'off in the Trim panel first.';
    }
    if (clip.speed != 1.0 || clip.speedCurve != SpeedCurve.none) {
      return 'Set the clip to plain 1x speed to make captions '
          'from it.';
    }
    return null;
  }

  // The Start flow: listen to the selected clip's used
  // window, group the heard segments into cues on the
  // timeline, and store them (one undo step) — replacing
  // the current lines only when the user turned Replace
  // on, adding alongside them otherwise. The captions set
  // is switched on and dressed in the Clipper look, the
  // style auto captions are made in.
  Future<void> _start() async {
    // The clip and its timeline place (the gates in build
    // keep Start unreachable without both, but stay safe).
    final clip = widget.state.selectedClip;
    if (clip == null) return;
    final timelineStart =
        clipTimelineStart(widget.state.project, clip);
    if (timelineStart == null) return;
    // Working on; earlier outcomes are stale now.
    setState(() {
      _working = true;
      _progress = 0;
      _error = '';
      _cancelled = false;
    });
    try {
      // Listen to exactly the used window of the clip's
      // file, in the picked language.
      final segments = await widget.recognizer.recognize(
        sourcePath: clip.sourcePath,
        windowStart: clip.trimStart,
        windowLength: clip.trimLength,
        language: _language,
        onProgress: (fraction) {
          if (mounted) setState(() => _progress = fraction);
        },
      );
      // The sheet may be gone by now (its dispose cancelled
      // the listen, so this is a guard, not an expectation).
      if (!mounted) return;
      // The heard segments as caption cues on the timeline.
      final cues = groupCaptionCues(
        segments,
        timelineStart: timelineStart,
      );
      // Heard segments always group into at least one cue;
      // an empty haul is the no-words outcome all the same,
      // said in the same words the recogniser uses.
      if (cues.isEmpty) {
        setState(() {
          _working = false;
          _error = 'No words could be heard in this clip. '
              'Auto captions work best on clear speech.';
        });
        return;
      }
      // The captions as they now stand (re-read: the store
      // below is the only write, one undo step).
      final current = widget.state.project.captions;
      // Replace only on the user's word; otherwise the new
      // cues join the lines already there (setCaptions
      // stores them sorted, as always).
      final lines = _replace ? cues : [...current.lines, ...cues];
      widget.state.setCaptions(
        current.copyWith(
          enabled: true,
          lines: lines,
          style: current.style.copyWith(look: CaptionLook.clipper),
        ),
      );
      // Done: answer the count (the screen announces it).
      Navigator.of(context).pop(cues.length);
    } on CaptionRecognitionException catch (e) {
      // A named failure: a cancel reads as its own line,
      // everything else as the error it is — the stored
      // captions were never touched either way.
      if (!mounted) return;
      setState(() {
        _working = false;
        if (e.code == 'cancelled') {
          _cancelled = true;
        } else {
          _error = e.message;
        }
      });
    } catch (e) {
      // An unexpected failure still shows its real reason
      // (LESSONS.md rule 3), never a generic "failed".
      if (!mounted) return;
      setState(() {
        _working = false;
        _error = '$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // The ambient scheme: the error tone for the failure line.
    final scheme = Theme.of(context).colorScheme;
    // The clip the sheet would listen to (for its name line).
    final clip = widget.state.selectedClip;
    // Why the listening cannot run, when it cannot.
    final gate = _gate;
    // How many worded caption lines already stand — the
    // replace choice only exists when there is something
    // to replace.
    final existing = widget.state.project.captions.lines
        .where((line) => line.hasText)
        .length;
    return SafeArea(
      child: Padding(
        // A key so tests can find the very sheet.
        key: const ValueKey<String>('auto-captions-sheet'),
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The sheet's name.
            Text(
              'Auto captions',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            // What happens, and the privacy promise, in plain
            // words: the listening is on the phone itself.
            const Text(
              'Cutroom listens to the selected clip on this '
              'phone and writes the captions for you. Nothing '
              'is uploaded.',
            ),
            // Which clip will be listened to.
            if (clip != null) ...[
              const SizedBox(height: 8),
              Text(
                'Selected clip: ${clip.fileName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
            const SizedBox(height: 12),
            // The language picker: one chip per offered
            // language — the recogniser is asked for exactly
            // the picked one, never quietly another.
            const Text(
              'Language',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final language in CaptionLanguage.values)
                  ChoiceChip(
                    // A key so tests can pick a language.
                    key: ValueKey<String>(
                      'auto-captions-language-${language.name}',
                    ),
                    label: Text(language.label),
                    selected: _language == language,
                    onSelected: _working
                        ? null
                        : (picked) {
                            if (picked) {
                              setState(() => _language = language);
                            }
                          },
                  ),
              ],
            ),
            // The replace choice, only when captions already
            // stand: replacing is asked, never assumed.
            if (existing > 0) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Replace the current captions '
                      '($existing line${existing == 1 ? '' : 's'})',
                    ),
                  ),
                  Switch(
                    // A key so tests can address the switch.
                    key: const ValueKey<String>('auto-captions-replace'),
                    value: _replace,
                    onChanged: _working
                        ? null
                        : (on) => setState(() => _replace = on),
                  ),
                ],
              ),
              // What the switch's position means, in plain
              // words, either way it stands.
              Text(
                _replace
                    ? 'Your current captions will be replaced '
                        'by the new ones.'
                    : 'Off: your current captions stay, and the '
                        'new ones are added with them.',
                style: const TextStyle(fontSize: 12),
              ),
            ],
            // The gate, when the listening cannot run.
            if (gate != null) ...[
              const SizedBox(height: 12),
              Text(gate),
            ],
            // A cancelled listen's line (not an error — the
            // user asked for it).
            if (_cancelled) ...[
              const SizedBox(height: 12),
              const Text(
                'Listening was cancelled — your captions were '
                'not changed.',
              ),
            ],
            // The last failure, in its own plain words.
            if (_error.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                _error,
                style: TextStyle(color: scheme.error),
              ),
            ],
            // While listening: the progress bar, its percent,
            // and the way out.
            if (_working) ...[
              const SizedBox(height: 16),
              LinearProgressIndicator(
                // A key so tests can find the progress bar.
                key: const ValueKey<String>('auto-captions-progress'),
                value: _progress,
              ),
              const SizedBox(height: 8),
              Text('Listening… ${(_progress * 100).round()}%'),
            ],
            const SizedBox(height: 16),
            // The sheet's actions: while listening, Cancel
            // (which stops the listen and keeps every stored
            // caption); at rest, Close and Start.
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (_working)
                  TextButton(
                    // A key so tests can cancel the listen.
                    key: const ValueKey<String>('auto-captions-cancel'),
                    onPressed: () => widget.recognizer.cancel(),
                    child: const Text('Cancel'),
                  )
                else
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Close'),
                  ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  // A key so tests can start the listen.
                  key: const ValueKey<String>('auto-captions-start'),
                  onPressed: (_working || gate != null) ? null : _start,
                  icon: const Icon(Icons.subtitles),
                  label: const Text('Start listening'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
