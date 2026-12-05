// photo_editor_screen.dart — the PHOTO editor: one still photo plus
// the same look tools the video editor has, in the same professional
// style (the photo wave — the app is a photo editor too now).
//
// The layout grammar mirrors the video editor (home_screen.dart)
// exactly, because the two screens are one family:
//   1. Header       — back button, the "Photo" title, and the
//                     always-visible accent Save button at the
//                     top-right (the header Export's twin).
//   2. Preview      — flexible height; the photo with its CURRENT
//                     look: the graded picture rendered by the
//                     photo preview service (the export's own base
//                     chain, downscaled — so it is the truth, only
//                     smaller), with the title and sticker drawn
//                     over it from the very PNGs the export will
//                     overlay, at the very placements the export
//                     uses. Until the first graded render lands,
//                     the plain photo shows. Wave 56 added the
//                     Before/After hold over the preview: hold
//                     the button and the all-rested original
//                     stands in the graded picture's place (the
//                     frame — shape, turns, straighten — kept,
//                     every edit rested, overlays included);
//                     let go and the edit returns. Holding never
//                     changes the stored edit.
//   3. Info row     — the photo's file name and a "Change photo"
//                     button (a new photo starts a fresh edit).
//                     Under it, the Edit file row (wave 38): the
//                     whole edit as a sendable file, an edit file
//                     opened onto this photo, and Replay — this
//                     same edit on another photo. Wave 42 added
//                     its fourth door: this same edit on MANY
//                     photos at once (a batch — see
//                     engine/photo_batch.dart).
//   4. Panel area   — appears while a tool is open (or while a
//                     save runs / has a result to show).
//   5. Tool line    — ONE fixed horizontal row: Filters, Text,
//                     Sticker, Size, Turn, Edits. The page never
//                     scrolls; tall panels cap their height and
//                     scroll inside, exactly like the video
//                     editor's. The Edits panel (wave 47) lists
//                     the edit's applied steps, each with an eye
//                     that rests it and a ✕ that removes it (see
//                     models/photo_edit_steps.dart).
//
// The edit itself is a PhotoEdit value (models/photo_edit.dart).
// Every change replaces it and auto-saves it as THE remembered
// photo edit (storage/photo_store.dart) — through the Settings
// auto-save switch, like the video projects — so leaving and
// coming back resumes where the user left off. Saving runs ONE
// ffmpeg command (engine/photo_command_builder.dart) and delivers
// the finished photo (JPEG, or PNG when chosen) into the
// Gallery's Pictures/Editor album.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../account/key_value_store.dart';
import '../engine/cutout_service.dart';
import '../engine/ffmpeg_command_builder.dart';
import '../engine/ffmpeg_runner.dart';
import '../engine/photo_batch.dart';
import '../engine/photo_command_builder.dart';
import '../engine/photo_preview_service.dart';
import '../engine/title_png.dart';
import '../models/background_settings.dart';
import '../models/cutout_settings.dart';
import '../models/double_exposure.dart';
import '../models/fix_settings.dart';
import '../models/photo_colour.dart';
import '../models/photo_edit.dart';
import '../models/photo_edit_steps.dart';
import '../models/photo_frame.dart';
import '../models/sticker_settings.dart';
import '../models/title_settings.dart';
import '../models/title_style_preset.dart';
import '../models/video_filter.dart';
import '../settings/editor_defaults.dart';
import '../storage/brand_store.dart';
import '../storage/look_file.dart';
import '../storage/looks_store.dart';
import '../storage/lut_store.dart';
import '../storage/media_saver.dart';
import '../storage/my_stickers_store.dart';
import '../storage/photo_edit_file.dart';
import '../storage/photo_store.dart';
import 'background_row.dart';
import 'brand_widgets.dart';
import 'cutout_sheet.dart';
import 'my_sticker_tile.dart';
import 'design_widgets.dart';

// Reads a photo file's displayed size (pixels, camera rotation
// applied — the size every app shows it at) by decoding it with
// the platform image codec. Answers null when the file cannot be
// decoded as a picture. Shared by this screen (Change photo) and
// the app shell (the first pick), so a photo's size is measured
// the same way everywhere.
Future<Size?> decodePhotoSize(String path) async {
  try {
    // Decode one frame: its size IS the displayed size.
    final bytes = await File(path).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      final frame = await codec.getNextFrame();
      // The frame's size, as a UI Size for the callers.
      final size = Size(
        frame.image.width.toDouble(),
        frame.image.height.toDouble(),
      );
      // The decoded pixels are not needed — only the size was.
      frame.image.dispose();
      return size;
    } finally {
      codec.dispose();
    }
  } catch (_) {
    // Not a readable picture (or it vanished): no size.
    return null;
  }
}

// Which tool panel is open above the tool line (none when null).
enum _PhotoTool { filters, text, sticker, size, turn, frame, edits }

class PhotoEditorScreen extends StatefulWidget {
  const PhotoEditorScreen({
    super.key,
    required this.initialEdit,
    this.keyValueStore,
    this.previewService,
    this.mediaSaver,
    this.runner,
    this.lutStore,
    this.autoSaveSwitch,
    this.onClose,
    this.secondPhotoPicker,
    this.lookShareService,
    this.lookFilePicker,
    this.photoEditShareService,
    this.photoEditFilePicker,
    this.anotherPhotoPicker,
    this.manyPhotosPicker,
    this.myStickersStore,
    this.stickerImagePicker,
    this.cutoutService,
    this.cutoutImagePicker,
  });

  // The photo edit this screen opens with (a resumed save, or a
  // fresh edit for a just-picked photo).
  final PhotoEdit initialEdit;

  // Optional string store behind the remembered photo save. The
  // app passes the real SharedPreferences-backed one; tests pass
  // an in-memory fake. Null = a real one is created.
  final KeyValueStore? keyValueStore;

  // Optional preview renderer. The app uses the platform default;
  // widget tests pass a fake that hands back a canned picture (or
  // none). Null = the platform default is created.
  final PhotoPreviewService? previewService;

  // Optional Gallery saver / share bridge. Tests pass one over a
  // mocked channel. Null = the real one is created.
  final MediaSaver? mediaSaver;

  // Optional ffmpeg executor for the Save render. Tests pass a
  // fake that "renders" instantly. Null = the platform default.
  final FfmpegRunner? runner;

  // Optional LUT importer for the Filters panel's "Add LUT" tile
  // (the video editor's seam, mirrored): the app uses the real
  // app-storage importer; tests pass a fake. Null = the real one
  // is created.
  final LutStore? lutStore;

  // Optional LIVE auto-save switch (see settings/editor_defaults):
  // the remembered photo save writes through it, exactly like the
  // video projects' saves. Null = always save (tests).
  final AutoSaveSwitch? autoSaveSwitch;

  // Optional close action for the header's back button: the shell
  // hands one in (it pops back to the shell). Null = the back
  // button pops the navigator itself.
  final VoidCallback? onClose;

  // Optional second-photo picker for the Filters panel's Double
  // Exposure section: answers the picked photo's path (or null
  // when the user cancels). The app leaves this null and the
  // section uses the platform file picker; widget tests pass a
  // fake that answers a canned path, so the section's add/remove
  // flow can be exercised without the platform picker — the
  // HomeScreen.overlayPicker seam, mirrored.
  final Future<String?> Function()? secondPhotoPicker;

  // Optional look-file bridge for the My Looks shelf's share /
  // bring-in flows (wave 35): writes a saved look out as a small
  // ".editorlook.json" file and reads a picked one back in. The
  // app leaves this null and the real cache-folder service is
  // created; widget tests pass a fake, so the flows run without
  // the platform storage channel — the video editor's seam,
  // mirrored.
  final LookShareService? lookShareService;

  // Optional look-file picker for the My Looks shelf's "Bring in
  // a look": answers the picked file's path (or null when the
  // user cancels). The app leaves this null and the shelf uses
  // the platform file picker; widget tests pass a fake that
  // answers a canned path — the HomeScreen.overlayPicker seam,
  // mirrored.
  final Future<String?> Function()? lookFilePicker;

  // Optional edit-file bridge for the Edit file row's save /
  // open flows (wave 38): writes the whole photo edit out as a
  // small ".editorphoto.json" file and reads a picked one back
  // in. The app leaves this null and the real cache-folder
  // service is created; widget tests pass a fake, so the flows
  // run without the platform storage channel — the look-file
  // seam, mirrored for the whole edit.
  final PhotoEditShareService? photoEditShareService;

  // Optional edit-file picker for the Edit file row's "Open an
  // edit file": answers the picked file's path (or null when the
  // user cancels). The app leaves this null and the row uses the
  // platform file picker; widget tests pass a fake that answers
  // a canned path.
  final Future<String?> Function()? photoEditFilePicker;

  // Optional photo picker for the Edit file row's "Use this edit
  // on another photo" (Replay): answers the picked photo's path
  // (or null when the user cancels). The app leaves this null
  // and the row uses the platform file picker; widget tests pass
  // a fake that answers a canned path — the secondPhotoPicker
  // seam, mirrored.
  final Future<String?> Function()? anotherPhotoPicker;

  // Optional multi-photo picker for the Edit file row's "Use
  // this edit on many photos" (wave 42): answers the picked
  // photos' paths (an empty list when the user cancels). The
  // app leaves this null and the row uses the platform file
  // picker in its multi mode; widget tests pass a fake that
  // answers canned paths — the anotherPhotoPicker seam, widened
  // to a handful of photos.
  final Future<List<String>> Function()? manyPhotosPicker;

  // Optional My Stickers shelf for the Sticker panel (wave 39):
  // imports the user's own photos into the app's storage and
  // keeps the shelf's path list. The app leaves this null and
  // the real app-storage shelf is created over the screen's
  // string store; widget tests pass a fake, so the shelf's
  // add/choose/delete flow runs without the platform storage
  // channel — the video editor's seam, mirrored.
  final MyStickersStore? myStickersStore;

  // Optional sticker-photo picker for the shelf's "Add a sticker
  // photo": answers the picked photo (or null when the user
  // cancels). The app leaves this null and the shelf uses the
  // platform file picker; widget tests pass a fake that answers
  // a canned pick — the HomeScreen.overlayPicker seam, mirrored.
  final Future<StickerImagePick?> Function()? stickerImagePicker;

  // Optional Person Cutout baker for the Edit file row's
  // Person Cutout flow (wave 73): cuts the person out of
  // this photo over a new background, and the edit then
  // stands on the cutout file (the original photo file is
  // never changed). The app uses the real baker over the
  // screen's own runner with the platform person
  // segmenter; widget tests pass a fake that records the
  // ask and writes dummy bytes. Null = the real baker is
  // created — the HomeScreen.cutoutService seam, mirrored.
  final PersonCutoutService? cutoutService;

  // Optional background-photo picker for the Cutout sheet's
  // image background (wave 73): answers the picked photo's
  // path, or null when the user cancelled. The app leaves
  // this null and the flow uses the platform file picker;
  // widget tests pass a fake that answers a canned path.
  final Future<String?> Function()? cutoutImagePicker;

  @override
  State<PhotoEditorScreen> createState() => _PhotoEditorScreenState();
}

class _PhotoEditorScreenState extends State<PhotoEditorScreen> {
  // The string store behind the remembered photo save: the one
  // handed in by the app (or a test's fake), otherwise the real
  // SharedPreferences-backed store.
  late final KeyValueStore _kv =
      widget.keyValueStore ?? SharedPreferencesKeyValueStore();

  // The remembered-photo store over that store.
  late final PhotoStore _photoStore = PhotoStore(_kv);

  // Engine pieces: the preview renderer (the platform default
  // unless a test handed one in), the Save render's executor, the
  // command builder, the overlay PNG drawer, and the Gallery
  // saver / share bridge.
  late final PhotoPreviewService _previews =
      widget.previewService ?? createDefaultPhotoPreviewService();
  late final FfmpegRunner _runner =
      widget.runner ?? createDefaultRunner();
  late final MediaSaver _mediaSaver = widget.mediaSaver ?? MediaSaver();
  // The LUT importer for the Filters panel's Add LUT tile: the
  // one handed in, otherwise the real app-storage importer (the
  // video editor's pattern, unchanged).
  late final LutStore _lutStore = widget.lutStore ?? AppLutStore();
  // The Person Cutout baker for the Edit file row's flow
  // (wave 73): the one handed in (tests) when there is one,
  // otherwise the platform default over the screen's own
  // runner — the Save render's executor, so one screen
  // never runs two engines.
  late final PersonCutoutService _cutoutService =
      widget.cutoutService ?? createDefaultCutoutService(runner: _runner);

  // The My Looks shelf (the user's own saved grades) over the
  // same string store as the photo save — the video editor reads
  // and writes the SAME shelf, so a look saved over a video is
  // waiting here too, and the other way round.
  late final LooksStore _looksStore = LooksStore(_kv);

  // The look-file bridge for the shelf's share / bring-in flows:
  // the one handed in (tests) when there is one, otherwise the
  // real cache-folder service.
  late final LookShareService _lookShare =
      widget.lookShareService ?? AppLookShareService();

  // The My Stickers shelf (the user's own photos as stickers,
  // wave 39) over the same string store — the video editor
  // reads and writes the SAME shelf, so a sticker photo added
  // over a video is waiting here too, and the other way round.
  late final MyStickersStore _myStickersStore =
      widget.myStickersStore ?? AppMyStickersStore(_kv);

  // The edit-file bridge for the Edit file row's save / open
  // flows (wave 38): the one handed in (tests) when there is one,
  // otherwise the real cache-folder service.
  late final PhotoEditShareService _editShare =
      widget.photoEditShareService ?? AppPhotoEditShareService();

  // The Edit file row's result line (wave 38): what the last
  // save / open / replay did, in plain words — the applied line,
  // a named gap (LUT, double exposure), or the one refusal.
  // Empty until one of the row's actions runs.
  String _editFileMessage = '';

  // The Person Cutout flow's state (Edit file row, wave 73):
  // [_cutoutBusy] rests the row's button while a bake runs
  // (the sheet carries the live progress and the Cancel);
  // [_cutoutMessage] is the flow's own outcome line under
  // the row — the made line, the cancelled line, or the
  // refusal/failure's plain words — '' until a bake lands.
  bool _cutoutBusy = false;
  String _cutoutMessage = '';

  // Batch state (wave 42): a batch of photos being rendered
  // with the current edit, one by one. _batching while it runs;
  // _batchProgress its spoken position ("Photo 2 of 5…");
  // _batchCancelRequested the Cancel button's flag (the runner
  // reads it between photos — the photo already rendering
  // finishes); _batchMessage the run's final summary, kept on
  // show until the panel's Done button (or the next flow that
  // replaces the session) clears it; _batchFailed colours that
  // summary red when any photo could not be done.
  bool _batching = false;
  String _batchProgress = '';
  bool _batchCancelRequested = false;
  String _batchMessage = '';
  bool _batchFailed = false;

  // A stamp that keeps back-to-back renders' temp files apart:
  // the single Save's renders are minutes apart, but a batch
  // renders one photo after another and two could land in the
  // same millisecond the temp name is minted from.
  int _renderStamp = 0;

  // The My Brand kit over the same string store — the video
  // editor and the shell read the SAME kit, so a colour saved
  // anywhere is offered everywhere the kit surfaces.
  late final BrandStore _brandStore = BrandStore(_kv);

  // The kit as loaded for the panels (the Text panel's brand
  // chips, the Size panel's background swatches). Starts empty;
  // the load in initState fills it.
  BrandKit _brandKit = BrandKit.empty;

  final PhotoCommandBuilder _builder = const PhotoCommandBuilder();
  final TitlePngRenderer _pngRenderer = TitlePngRenderer();

  // The edit being worked on — replaced whole on every change.
  late PhotoEdit _edit = widget.initialEdit;

  // The title field's controller (typing writes into the edit on
  // every change, like the video Text panel).
  late final TextEditingController _titleController =
      TextEditingController(text: widget.initialEdit.title.text);

  // Which tool panel is open (null = none).
  _PhotoTool? _openTool;

  // The picture on show in the preview: the graded preview file
  // once one has landed, the plain source photo until then (and
  // whenever a render fails — the preview service answers null
  // and what is on show simply stays).
  File? _baseFile;
  // The on-show picture's pixel size (drives the preview's shape
  // and the overlay PNGs' render width).
  Size? _baseSize;

  // The overlay PNGs currently drawn over the preview, with their
  // pixel sizes (the export draws the same PNGs at full size).
  File? _titlePng;
  Size? _titlePngSize;
  File? _stickerPng;
  Size? _stickerPngSize;

  // Counters that keep a slow older refresh from overwriting a
  // newer one's results.
  int _previewGeneration = 0;
  int _overlayGeneration = 0;

  // Before/After compare state (wave 56): while the hold
  // button over the preview is held, the preview shows the
  // photo with NO edits at all — the all-rested render asked
  // from the same preview service (see _loadCompareOriginal).
  // Holding is LOOKING, never editing: the stored edit is
  // never touched by any of this, and the graded picture is
  // kept exactly as it was, so letting go restores it with no
  // new render.
  // True while the finger is on the hold button.
  bool _compareHeld = false;
  // The all-rested render, once one has landed. Null = not
  // asked yet, or none could be made (the hold then simply
  // has nothing extra to show).
  File? _compareFile;
  // The all-rested render's pixel size.
  Size? _compareSize;
  // The edit (its JSON spelling) the all-rested render belongs
  // to: any commit changes the spelling, and a render made for
  // an older edit is never shown for a newer one.
  String _compareKey = '';
  // The compare loads' own generation counter, the preview
  // refresh's habit.
  int _compareGeneration = 0;

  // Save state: busy flag, the result message (plain words only),
  // whether it is a failure, and the internal temp path of the
  // last saved photo — kept ONLY for the Share button, never shown.
  bool _saving = false;
  String _saveMessage = '';
  bool _saveFailed = false;
  String? _lastSavedPath;

  // Local filter slider positions (the Filters panel's drag
  // values). They start from the edit's stored look, move freely
  // while dragging, and land in the edit when the finger lifts —
  // the video Filters panel's habit, so one drag is one change.
  // The Fix section's Denoise slider position (the fix's dose),
  // with the same drag habit as the look sliders below.
  late double _fltDenoise = widget.initialEdit.fix.denoise.toDouble();
  late double _fltBrightness = widget.initialEdit.filter.brightness;
  late double _fltContrast = widget.initialEdit.filter.contrast;
  late double _fltSaturation = widget.initialEdit.filter.saturation;
  late double _fltHighlights = widget.initialEdit.filter.highlights;
  late double _fltShadows = widget.initialEdit.filter.shadows;
  late double _fltSharpen = widget.initialEdit.filter.sharpen;
  late double _fltWarmth = widget.initialEdit.filter.warmth;
  late double _fltTint = widget.initialEdit.filter.tint;
  // The Levels trio's slider positions (whole numbers -100..100,
  // the way the shared filter model stores them), same drag habit.
  late double _fltBlackPoint =
      widget.initialEdit.filter.blackPoint.toDouble();
  late double _fltMidtones = widget.initialEdit.filter.midtones.toDouble();
  late double _fltWhitePoint =
      widget.initialEdit.filter.whitePoint.toDouble();
  late double _fltIntensity = widget.initialEdit.filter.intensity * 100;
  // The Character dose as a percentage, like the video panel's.
  late double _fltCharacter = widget.initialEdit.filter.character * 100;

  // The Colour section's local slider positions (the deep-colour
  // shelf's drag values — models/photo_colour.dart), with the
  // same drag habit as the look sliders above: they move freely
  // while dragging and land in the edit when the finger lifts.
  late double _clrVibrance =
      widget.initialEdit.colour.vibrance.toDouble();
  // The six Colour Mix band positions, keyed by band so the
  // section's band loop and the sync below share one table.
  late final Map<ColourMixBand, double> _clrMix = {
    for (final band in ColourMixBand.values)
      band: widget.initialEdit.colour.mixDose(band).toDouble(),
  };
  // The six Colour Grading axis positions (warmth/tint per range).
  late double _clrShadowsWarmth =
      widget.initialEdit.colour.shadowsWarmth.toDouble();
  late double _clrShadowsTint =
      widget.initialEdit.colour.shadowsTint.toDouble();
  late double _clrMidtonesWarmth =
      widget.initialEdit.colour.midtonesWarmth.toDouble();
  late double _clrMidtonesTint =
      widget.initialEdit.colour.midtonesTint.toDouble();
  late double _clrHighlightsWarmth =
      widget.initialEdit.colour.highlightsWarmth.toDouble();
  late double _clrHighlightsTint =
      widget.initialEdit.colour.highlightsTint.toDouble();
  // The two finishing amounts.
  late double _clrGrain = widget.initialEdit.colour.grain.toDouble();
  late double _clrVignette =
      widget.initialEdit.colour.vignette.toDouble();

  // The Turn panel's Straighten slider position (whole degrees),
  // with the same drag habit as the look sliders: it moves freely
  // while dragging and lands in the edit when the finger lifts.
  late double _turnStraighten =
      widget.initialEdit.straighten.toDouble();

  // The Double Exposure section's opacity slider position (a
  // percentage), same drag habit: free while dragging, committed
  // to the edit on the finger's lift.
  late double _dxOpacity =
      widget.initialEdit.doubleExposure.opacity.toDouble();

  // The My Looks shelf as last loaded from the store (newest
  // first), shown as tiles under the Filters panel's preset grid.
  // Loaded when the screen starts and refreshed whenever the
  // Filters panel opens or the shelf changes (save / delete).
  List<SavedLook> _myLooks = [];

  // The My Looks section's last plain-words outcome: set when an
  // applied look's LUT file was gone (the rest of the look was
  // applied and the gap is named here), and by the share /
  // bring-in flows (wave 35: a look saved from a file, a LUT that
  // stayed behind, a file refused, a share that failed), cleared
  // by the next clean apply or save. Shown under the tiles.
  String _lookMessage = '';

  // The My Stickers shelf as last loaded from the store (the
  // stored copies' paths, newest first), shown as thumbnails in
  // the Sticker panel. Loaded when the screen starts and
  // refreshed whenever the shelf changes (add / delete).
  List<String> _myStickers = [];

  // The My Stickers section's last plain-words outcome: set when
  // an add's copy could not be made (the real reason), cleared
  // by the next clean add. Shown under the thumbnails.
  String _myStickerMessage = '';

  @override
  void initState() {
    super.initState();
    // The preview starts as the plain photo itself...
    _baseFile = File(_edit.sourcePath);
    // ...with its known size when the edit carries one.
    if (_edit.sourceWidth > 0 && _edit.sourceHeight > 0) {
      _baseSize = Size(
        _edit.sourceWidth.toDouble(),
        _edit.sourceHeight.toDouble(),
      );
    } else {
      // Unknown size (an old save): measure the file itself.
      unawaited(_measureSource());
    }
    // Then the graded preview and the overlay PNGs are asked for.
    unawaited(_refreshPreview());
    unawaited(_refreshOverlays());
    // And the My Looks shelf is loaded for the Filters panel's
    // tiles (fire-and-forget: the tiles appear when it lands).
    unawaited(_loadMyLooks());
    // Load the My Stickers shelf for the Sticker panel's
    // thumbnails (fire-and-forget, the same habit).
    unawaited(_loadMyStickers());
    // Load the My Brand kit for the panels' brand pieces
    // (fire-and-forget, the same habit).
    unawaited(_loadBrandKit());
  }

  @override
  void dispose() {
    // The title field's controller dies with the screen.
    _titleController.dispose();
    super.dispose();
  }

  // Measures the source photo's displayed size and adopts it as
  // the preview's shape (only while nothing better has landed).
  Future<void> _measureSource() async {
    // The decoded size, or null when unreadable.
    final size = await decodePhotoSize(_edit.sourcePath);
    if (!mounted || size == null) return;
    // A graded preview may have landed meanwhile — it wins.
    if (_baseFile?.path != _edit.sourcePath) return;
    setState(() => _baseSize = size);
  }

  // ---- committing changes ---------------------------------------

  // Replaces the edit with [next], remembers it (through the
  // auto-save switch), and refreshes what the change affects: the
  // graded preview when the base picture changed, the overlay
  // PNGs when the title/sticker (or the base's width) changed.
  void _commit(
    PhotoEdit next, {
    bool baseChanged = true,
    bool overlaysChanged = true,
  }) {
    setState(() => _edit = next);
    // The remembered save, gated by the Settings switch exactly
    // like the video projects' saves. Fire-and-forget: a failed
    // write must never disturb the editing itself.
    if (widget.autoSaveSwitch?.enabled ?? true) {
      unawaited(_photoStore.save(next));
    }
    // A new base refreshes the overlays too when it lands (the
    // overlay PNGs are drawn at the base's width) — so when the
    // base is changing, the overlay refresh rides on it instead
    // of running twice.
    if (baseChanged) {
      unawaited(_refreshPreview());
    } else if (overlaysChanged) {
      unawaited(_refreshOverlays());
    }
  }

  // Commits a new filter look (preset, intensity or adjustments):
  // the base picture changes; the overlays ride on its refresh.
  void _commitFilter(FilterSettings filter) {
    _commit(_edit.copyWith(filter: filter), overlaysChanged: false);
  }

  // Commits a new Fix shelf (the Filters panel's Fix section):
  // the base picture changes exactly as a look change does — the
  // fix is part of the base picture, under the overlays. Stored
  // clamped, like the video state's setFix.
  void _commitFix(FixSettings fix) {
    _commit(_edit.copyWith(fix: fix.clamped()), overlaysChanged: false);
  }

  // Commits a new deep-colour shelf (the Filters panel's Colour
  // section): the base picture changes exactly as a look change
  // does — the shelf is part of the base picture, under the
  // overlays. Stored clamped, like the fix.
  void _commitColour(PhotoColourSettings colour) {
    _commit(
      _edit.copyWith(colour: colour.clamped()),
      overlaysChanged: false,
    );
  }

  // ---- preview + overlays ----------------------------------------

  // Asks the preview service for the current look's graded
  // picture and swaps it in when it lands; then refreshes the
  // overlay PNGs (they are drawn at the new base's width).
  Future<void> _refreshPreview() async {
    // This refresh's ticket; a newer refresh invalidates it.
    final generation = ++_previewGeneration;
    // The graded picture, or null when none could be made.
    final file = await _previews.previewFor(_edit);
    if (!mounted || generation != _previewGeneration) return;
    // No preview: what is on show stays (the plain photo, or the
    // previous graded picture).
    if (file == null) return;
    // The graded picture's own size (its shape is the truth).
    final size = await decodePhotoSize(file.path);
    if (!mounted || generation != _previewGeneration) return;
    setState(() {
      _baseFile = file;
      if (size != null) _baseSize = size;
    });
    // The overlays are drawn at the base's width — redraw them.
    unawaited(_refreshOverlays());
  }

  // The current edit's identity, for the compare render's
  // freshness check: the edit's own JSON spelling (the models
  // carry no == of their own, and the spelling is stable for
  // the same value).
  String get _editKey => jsonEncode(_edit.toJson());

  // True while the all-rested picture is the one on show: the
  // finger is down AND a render for the CURRENT edit actually
  // landed. In the render-failed world a hold changes nothing
  // on screen — no tag stands over the graded picture claiming
  // to be the original, and no fake picture is ever drawn.
  bool get _showingOriginal =>
      _compareHeld && _compareFile != null && _compareKey == _editKey;

  // The finger went down on the hold button: the original
  // comes on show, asking for its render first when this
  // edit's has not landed (a failed ask is simply retried on
  // the next hold — the service's cache may have it by then).
  void _holdCompareStart() {
    setState(() => _compareHeld = true);
    if (!_showingOriginal) unawaited(_loadCompareOriginal());
  }

  // The finger left the hold button (or the gesture was
  // cancelled): the graded picture returns — it never left
  // its fields, so nothing needs re-rendering.
  void _holdCompareEnd() {
    if (!_compareHeld) return;
    setState(() => _compareHeld = false);
  }

  // Asks the preview service for the all-rested picture: the
  // current edit with every EDIT step rested at once
  // (models/photo_edit_steps.dart) — no fix, no look, no deep
  // colour, no second photo — while the photo's FRAME stays:
  // its canvas shape, its turns and flip, and its straighten
  // angle are the photo as it stands, not edits laid over it.
  // The ask rides the ONE preview path: the service's builder
  // renders from the effective edit, so a rested step is
  // skipped there exactly as the Edits list's shut eyes are
  // skipped in the ordinary preview and the Save. The stored
  // edit is never changed — the rested value is a throwaway
  // copy, and its shut eyes sit in the service's cache key, so
  // the rested render never stands in for the graded one.
  Future<void> _loadCompareOriginal() async {
    // This load's ticket and the edit it answers for.
    final generation = ++_compareGeneration;
    final key = _editKey;
    // The all-rested copy of the edit as it stands NOW.
    final rested = photoEditFullyRested(_edit);
    // The rested picture, or null when none could be made.
    final file = await _previews.previewFor(rested);
    if (!mounted || generation != _compareGeneration) return;
    // No preview: what is on show stays, and the hold simply
    // has nothing extra to show.
    if (file == null) return;
    // The rested picture's own size (its shape is the truth —
    // the frame steps it kept make it the graded base's shape,
    // but the render's own measure is what is trusted).
    final size = await decodePhotoSize(file.path);
    if (!mounted || generation != _compareGeneration) return;
    setState(() {
      _compareFile = file;
      _compareSize = size;
      _compareKey = key;
    });
  }

  // (Re)draws the title and sticker PNGs at the current base
  // picture's width, so the preview's overlays sit at exactly the
  // sizes the export will draw at full width.
  Future<void> _refreshOverlays() async {
    // This refresh's ticket; a newer refresh invalidates it.
    final generation = ++_overlayGeneration;
    // The width the PNGs are drawn for (the base's pixel width;
    // without a known size there is nothing honest to draw at).
    final width = (_baseSize?.width ?? 0).round();
    if (width <= 0) return;

    // The edit as the export sees it (wave 47): a step whose
    // eye is shut in the Edits list is skipped here too — the
    // preview's overlays are drawn from the effective edit, so
    // a rested title or sticker leaves the preview exactly as
    // it leaves the Save.
    final effective = effectivePhotoEdit(_edit);

    // The title PNG, when the effective edit has a title.
    if (effective.title.hasTitle) {
      try {
        // Drawn by the export's own renderer, at this width.
        final path = await _pngRenderer.render(
          settings: effective.title,
          exportWidth: width,
          outputPath:
              '${Directory.systemTemp.path}/editor_photo_title.png',
        );
        // The PNG's size, for exact placement in the preview.
        final size = await decodePhotoSize(path);
        if (!mounted || generation != _overlayGeneration) return;
        setState(() {
          _titlePng = File(path);
          _titlePngSize = size;
        });
      } catch (_) {
        // A failed draw leaves no title on the preview (the
        // export would fail loudly instead — see _save).
        if (mounted && generation == _overlayGeneration) {
          setState(() => _titlePng = null);
        }
      }
    } else if (_titlePng != null) {
      setState(() => _titlePng = null);
    }

    // The sticker PNG, when the effective edit has a sticker:
    // the badge pill when a badge is chosen, the user's own
    // photo resized when a photo is chosen, the emoji glyph
    // otherwise. A photo sticker whose file has left the phone
    // is skipped QUIETLY here — the preview simply shows no
    // sticker; the gap is named by the Save's result line, not
    // by the preview (the missing-part rule's two halves).
    final sticker = effective.sticker;
    if (sticker.hasSticker &&
        !(sticker.imagePath.isNotEmpty &&
            !File(sticker.imagePath).existsSync())) {
      try {
        // Drawn by the export's own renderer, at this width.
        final path = sticker.badge != null
            ? await _pngRenderer.renderBadge(
                badge: sticker.badge!,
                size: sticker.size,
                exportWidth: width,
                outputPath:
                    '${Directory.systemTemp.path}/editor_photo_sticker.png',
              )
            : sticker.imagePath.isNotEmpty
                ? await _pngRenderer.renderImageSticker(
                    imagePath: sticker.imagePath,
                    size: sticker.size,
                    exportWidth: width,
                    outputPath:
                        '${Directory.systemTemp.path}/editor_photo_sticker.png',
                  )
                : await _pngRenderer.renderSticker(
                    emoji: sticker.emoji,
                    size: sticker.size,
                    exportWidth: width,
                    outputPath:
                        '${Directory.systemTemp.path}/editor_photo_sticker.png',
                  );
        // The PNG's size, for exact placement in the preview.
        final size = await decodePhotoSize(path);
        if (!mounted || generation != _overlayGeneration) return;
        setState(() {
          _stickerPng = File(path);
          _stickerPngSize = size;
        });
      } catch (_) {
        // A failed draw leaves no sticker on the preview.
        if (mounted && generation == _overlayGeneration) {
          setState(() => _stickerPng = null);
        }
      }
    } else if (_stickerPng != null) {
      setState(() => _stickerPng = null);
    }
  }

  // ---- picking a different photo ----------------------------------

  // The "Change photo" flow: pick another picture, measure it,
  // and start a FRESH edit for it (a new photo never inherits the
  // old photo's look by accident).
  Future<void> _changePhoto() async {
    // file_picker with the image type (the Add Video flow's twin).
    final files = await FilePicker.pickFiles(type: FileType.image);
    // The user cancelled the picker: nothing to do.
    if (files.isEmpty || !mounted) return;
    // The one chosen file (single pick — one photo per edit).
    final path = files.first.path;
    if (path == null) return;
    // The new photo's displayed size, for the canvas maths.
    final size = await decodePhotoSize(path);
    if (!mounted) return;
    // The fresh edit: the new photo, every choice at its default.
    final fresh = PhotoEdit(
      sourcePath: path,
      sourceWidth: size?.width.round() ?? 0,
      sourceHeight: size?.height.round() ?? 0,
    );
    // The title field empties with the fresh edit, the old save
    // result goes away, the sliders re-start from the defaults,
    // and the preview restarts from the plain new photo.
    _titleController.text = '';
    _syncFilterLocals(fresh.filter);
    // The fresh edit's fix is the default one: its slider too.
    _fltDenoise = fresh.fix.denoise.toDouble();
    // The fresh edit's colour shelf is the default one too: its
    // sliders restart from it.
    _syncColourLocals(fresh.colour);
    // The fresh edit stands straight and has no second photo:
    // the Straighten and Double Exposure sliders restart too.
    _turnStraighten = fresh.straighten.toDouble();
    _dxOpacity = fresh.doubleExposure.opacity.toDouble();
    setState(() {
      _baseFile = File(path);
      _baseSize = size;
      _saveMessage = '';
      _saveFailed = false;
      _lastSavedPath = null;
      // The Edit file row's last word belonged to the old edit.
      _editFileMessage = '';
      // So did a batch summary, if one was on show.
      _batchMessage = '';
    });
    _commit(fresh);
  }

  // ---- person cutout --------------------------------------

  // The Edit file row's Person Cutout flow (wave 73): open
  // the shared setup sheet — the photo, the three
  // backgrounds, the still's limits in plain words — and,
  // on the sheet's Make, bake the cutout through the
  // screen's cutout service seam. The finished photo
  // becomes THIS edit's photo (the Change photo swap's
  // shape, minus the fresh defaults: the edit's look rides
  // onto the cutout, because the cutout is this photo with
  // a new background, not a new photo). The original photo
  // file is never changed — the bake writes a new file and
  // the edit stands on it; Change photo remains the way
  // back. This editor has no Undo (the Edits panel says
  // so), and the outcome line says exactly what happened.
  Future<void> _openPhotoCutoutSheet() async {
    // The photo's size: the edit's stored facts, or a fresh
    // measure when they were never probed.
    var width = _edit.sourceWidth;
    var height = _edit.sourceHeight;
    if (width <= 0 || height <= 0) {
      // The decoded size, or the edit's zeros when the
      // photo cannot be read (the bake then refuses in its
      // own "size is not known" words).
      final size = await decodePhotoSize(_edit.sourcePath);
      if (!mounted) return;
      if (size != null) {
        width = size.width.round();
        height = size.height.round();
      }
    }
    // The screen may be gone by now.
    if (!mounted) return;
    // A fresh attempt retires the last bake's outcome line.
    setState(() => _cutoutMessage = '');
    // The setup sheet itself: it owns the choice, the
    // progress and the Cancel, and calls back to bake.
    // Drag-to-dismiss is OFF, like the video editor's
    // sheet: a bake in flight must not be dismissible by
    // accident.
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      builder: (sheetContext) => CutoutSheet(
        frameFile: File(_edit.sourcePath),
        aspect: width > 0 && height > 0 ? width / height : 4 / 3,
        introText: 'Keeps the person in this photo and replaces '
            'the background behind them. It runs on this '
            'phone \u2014 nothing is uploaded. This edit will '
            'stand on the cutout photo; your original photo '
            'file is not changed.',
        limitsText: 'The outline is read once, at up to 720 '
            'wide, then stretched back to the photo\u2019s '
            'full size \u2014 edges can be soft where hair '
            'meets the background.',
        blockedReason: null,
        pickBackgroundImage:
            widget.cutoutImagePicker ?? _pickCutoutImageFromFiles,
        onApply: (settings, onProgress, token) => _applyPhotoCutout(
          settings,
          onProgress,
          token,
          photoWidth: width,
          photoHeight: height,
        ),
        onCancelRun: _cutoutService.cancelCurrentRun,
      ),
    );
  }

  // The platform route behind the Cutout sheet's
  // background-photo pick: the system file picker in image
  // mode (the Change photo flow's twin). Answers the
  // picked photo's path, or null when the user cancelled
  // (or the platform handed back no usable file).
  Future<String?> _pickCutoutImageFromFiles() async {
    // file_picker with the image type.
    final files = await FilePicker.pickFiles(type: FileType.image);
    // The user cancelled the picker: nothing to do.
    if (files.isEmpty) return null;
    // The one chosen file's path (see the video twin).
    return files.first.path;
  }

  // One still cutout bake for the current photo with the
  // sheet's [settings]: bake through the service (its
  // progress and the token ride through), then swap the
  // edit onto the finished file. Answers null when the
  // bake landed (the sheet then closes), or the failure's
  // plain words (the sheet stays open and shows them, and
  // the row's outcome line carries them too). A cancelled
  // bake answers the word 'cancelled', which the sheet
  // reads off its token and closes on.
  Future<String?> _applyPhotoCutout(
    CutoutSettings settings,
    CutoutProgress onProgress,
    CutoutCancelToken token, {
    required int photoWidth,
    required int photoHeight,
  }) async {
    // The busy flag rests the row's button meanwhile.
    setState(() => _cutoutBusy = true);
    try {
      // The bake itself, through the screen's seam.
      final result = await _cutoutService.cutoutStill(
        photoPath: _edit.sourcePath,
        photoWidth: photoWidth,
        photoHeight: photoHeight,
        settings: settings,
        token: token,
        onProgress: onProgress,
      );
      // The screen may be gone by now.
      if (!mounted) return null;
      // The swap: the preview's base follows the new file,
      // and the last save's word belonged to the old photo
      // (the Change photo habit) — then the edit itself is
      // committed onto the cutout, its look untouched.
      setState(() {
        _baseFile = File(result.filePath);
        _baseSize =
            Size(result.width.toDouble(), result.height.toDouble());
        _saveMessage = '';
        _saveFailed = false;
        _lastSavedPath = null;
        _cutoutMessage = 'Person cutout made \u2014 this edit now '
            'stands on the cutout photo. Your original photo '
            'was not changed.';
      });
      _commit(_edit.copyWith(
        sourcePath: result.filePath,
        sourceWidth: result.width,
        sourceHeight: result.height,
      ));
      // Landed: the sheet closes.
      return null;
    } on CutoutCancelled {
      // The user's own stop: the row's line says so, and
      // the sheet closes on its token (see the header).
      if (mounted) {
        setState(() => _cutoutMessage =
            'Person cutout cancelled \u2014 nothing was changed.');
      }
      return 'cancelled';
    } on CutoutException catch (e) {
      // A named refusal or failure: the row's line and the
      // sheet both carry its plain words; the edit stands
      // on the photo it stood on.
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

  // Starts the local filter slider values from a stored look
  // (the panel opening, and a fresh photo's defaults).
  void _syncFilterLocals(FilterSettings look) {
    _fltBrightness = look.brightness;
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

  // Starts the Colour section's local slider values from a
  // stored shelf (a fresh photo's defaults, a Reset colour).
  void _syncColourLocals(PhotoColourSettings colour) {
    _clrVibrance = colour.vibrance.toDouble();
    for (final band in ColourMixBand.values) {
      _clrMix[band] = colour.mixDose(band).toDouble();
    }
    _clrShadowsWarmth = colour.shadowsWarmth.toDouble();
    _clrShadowsTint = colour.shadowsTint.toDouble();
    _clrMidtonesWarmth = colour.midtonesWarmth.toDouble();
    _clrMidtonesTint = colour.midtonesTint.toDouble();
    _clrHighlightsWarmth = colour.highlightsWarmth.toDouble();
    _clrHighlightsTint = colour.highlightsTint.toDouble();
    _clrGrain = colour.grain.toDouble();
    _clrVignette = colour.vignette.toDouble();
  }

  // The Filters panel's "Add LUT" flow — the video editor's flow,
  // mirrored: pick one .cube file, copy it into the app's own
  // storage (the picked path itself may live in a cache that
  // vanishes — the edit must never point at it), and load the
  // stored copy as the edit's grade. Loading a LUT replaces the
  // preset in the grade slot, exactly as choosing a preset later
  // replaces the LUT.
  Future<void> _pickLut() async {
    // file_picker with the custom type pinned to .cube files —
    // the only LUT format the export's lut3d reads.
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['cube'],
    );
    // The user cancelled the picker: nothing to do.
    if (files.isEmpty) return;
    // The one chosen file (single pick — one grade per photo).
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
      // Copy the file into the app's own storage; the edit keeps
      // the STORED path, never the picker's.
      final storedPath = await _lutStore.importLut(path, file.name);
      // The screen may be gone by now (it cannot be, but stay safe).
      if (!mounted) return;
      // Load the LUT on the edit: the grade slot's source swaps
      // from any preset to this LUT (one change, like the video's).
      _commitFilter(_edit.filter.copyWith(
        preset: VideoFilterPreset.none,
        lutPath: storedPath,
        lutName: file.name,
      ));
    } catch (e) {
      // The copy failed: show the real reason (LESSONS.md rule 3).
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not add the LUT: $e')),
      );
    }
  }

  // ---- saving ------------------------------------------------------

  // The photo editor's ONE render core: draw [edit]'s overlay
  // PNGs at its export width, build the ONE ffmpeg command, run
  // it into a private temp file, and answer the runner's result
  // plus whether the edit's photo sticker had to be left out
  // (its file gone — the photo is still made, without it, and
  // the CALLER names the gap: the single Save in its result
  // line; a batch shares one sticker across all its photos, so
  // it leaves the gap unnamed there). The single Save and the
  // batch (wave 42) both render through here — a photo is made
  // the same way however many are being made. Drawing or
  // building failures throw with the real reason; a failed
  // RENDER answers through the result, as the runner reports it.
  Future<({ExportResult result, bool stickerImageMissing})> _renderEdit(
    PhotoEdit edit,
  ) async {
    // The edit as the export sees it (wave 47): the builder
    // honours the Edits list's shut eyes in the chain itself;
    // the decisions made HERE — the export width, and whether
    // the title/sticker PNGs are drawn at all — read the same
    // effective edit, so a rested title draws no PNG, a rested
    // sticker likewise, and a rested Size saves at the photo's
    // own shape.
    final effective = effectivePhotoEdit(edit);
    // The export's own width: the finished photo's exact width
    // (the PNGs are drawn at it, so the title and sticker scale
    // with the frame exactly as the panels promised). Falls back
    // to the oriented source width when the size is unknown.
    final outSize = photoOutputSize(effective);
    final exportWidth = outSize.width > 0
        ? outSize.width
        : photoOrientedSize(effective).width > 0
            ? photoOrientedSize(effective).width
            : 1080;

    // When the effective edit has a title, draw it into a PNG
    // first — the builder overlays that picture on the finished
    // photo.
    TitleOverlay? titleOverlay;
    if (effective.title.hasTitle) {
      final pngPath = await _pngRenderer.render(
        settings: effective.title,
        exportWidth: exportWidth,
        outputPath:
            '${Directory.systemTemp.path}/editor_photo_title_full.png',
      );
      titleOverlay = TitleOverlay(
        pngPath: pngPath,
        position: effective.title.position,
        timing: effective.title.timing,
      );
    }
    // When the edit has a sticker, draw it into a PNG too — the
    // emoji glyph, the badge pill when a badge is chosen, or
    // the user's own photo resized when a photo is chosen. A
    // photo sticker whose file is gone is not drawn: the
    // photo is still made, without it, and the gap is flagged
    // for the caller to name (the missing-part rule — see the
    // header).
    StickerOverlay? stickerOverlay;
    // The photo-sticker gap (see above): true when the
    // sticker is a photo whose file has left the phone.
    var stickerImageMissing = false;
    if (effective.sticker.hasSticker) {
      final sticker = effective.sticker;
      if (sticker.imagePath.isNotEmpty &&
          !File(sticker.imagePath).existsSync()) {
        stickerImageMissing = true;
      } else {
        final pngPath = sticker.badge != null
            ? await _pngRenderer.renderBadge(
                badge: sticker.badge!,
                size: sticker.size,
                exportWidth: exportWidth,
                outputPath:
                    '${Directory.systemTemp.path}/editor_photo_sticker_full.png',
              )
            : sticker.imagePath.isNotEmpty
                ? await _pngRenderer.renderImageSticker(
                    imagePath: sticker.imagePath,
                    size: sticker.size,
                    exportWidth: exportWidth,
                    outputPath:
                        '${Directory.systemTemp.path}/editor_photo_sticker_full.png',
                  )
                : await _pngRenderer.renderSticker(
                    emoji: sticker.emoji,
                    size: sticker.size,
                    exportWidth: exportWidth,
                    outputPath:
                        '${Directory.systemTemp.path}/editor_photo_sticker_full.png',
                  );
        stickerOverlay = StickerOverlay(
          pngPath: pngPath,
          position: sticker.position,
          timing: sticker.timing,
        );
      }
    }

    // The render target: a private temp file only the app can
    // see. It is an intermediate — the Gallery copy is the real
    // delivery. Its ending is the save format's: ffmpeg picks
    // the encoder from it, so a PNG save must end in .png. The
    // stamp keeps a batch's back-to-back renders from ever
    // sharing one path.
    final outputPath = '${Directory.systemTemp.path}'
        '/editor_photo_${DateTime.now().millisecondsSinceEpoch}'
        '_${_renderStamp++}.${edit.saveFormat.extension}';
    // Build the ONE ffmpeg command for this edit.
    final args = _builder.build(
      edit: edit,
      outputPath: outputPath,
      title: titleOverlay,
      sticker: stickerOverlay,
    );
    // Run the render and answer its result (plus the gap flag).
    final result = await _runner.run(args, outputPath: outputPath);
    return (result: result, stickerImageMissing: stickerImageMissing);
  }

  // The batch's render seam (wave 42): the shared render core,
  // with a failed render turned into a throw carrying ffmpeg's
  // real words — the batch runner records the photo as not
  // done and moves on to the next one.
  Future<String> _renderOneForBatch(PhotoEdit edit) async {
    // Render through the one core.
    final rendered = await _renderEdit(edit);
    // A failed render is this photo's failure, in its words.
    if (!rendered.result.success) {
      throw PhotoBatchRenderException(rendered.result.errorMessage);
    }
    // The finished photo's temp path, for the Gallery save.
    return rendered.result.outputPath;
  }

  // The Save flow: render the current edit through the shared
  // core, then deliver the finished photo into the Gallery's
  // Pictures/Editor album — a JPEG, or a PNG when the Size
  // panel's format says so. The result speaks plain words only;
  // a failure shows the REAL error text (LESSONS.md rule 3),
  // never a raw internal path.
  Future<void> _save() async {
    // Reset the save UI: busy, no stale message, and the Save
    // panel open so the user watches the result where it happens.
    setState(() {
      _saving = true;
      _saveMessage = '';
      _saveFailed = false;
      _openTool = null;
      // A new save replaces the old one — no stale Share button.
      _lastSavedPath = null;
      // A batch summary on show belonged to an earlier run.
      _batchMessage = '';
    });

    try {
      // Render the current edit through the shared core (the
      // overlay PNGs at the export's own width, the ONE ffmpeg
      // command, the run) — the same core a batch renders
      // through, so a photo is made one way however it is saved.
      final rendered = await _renderEdit(_edit);
      final result = rendered.result;
      final stickerImageMissing = rendered.stickerImageMissing;
      if (!mounted) return;
      // The render itself failed: show ffmpeg's real error.
      if (!result.success) {
        setState(() {
          _saving = false;
          _saveFailed = true;
          _saveMessage = 'Saving failed:\n${result.errorMessage}';
        });
        return;
      }
      // The photo exists. Remember it for the Share button (the
      // path itself stays invisible).
      _lastSavedPath = result.outputPath;
      // Deliver it to the Gallery under a friendly dated name —
      // the format's own, so a PNG save lands as a .png (which
      // is also what makes the Android side file it under the
      // PNG type).
      try {
        await _mediaSaver.saveImageToGallery(
          result.outputPath,
          _edit.saveFormat == PhotoSaveFormat.png
              ? pngImageDisplayName(DateTime.now())
              : imageDisplayName(DateTime.now()),
        );
        if (!mounted) return;
        // Plain-words success: where the photo went, nothing
        // more — plus the photo-sticker gap line when the
        // sticker's photo was gone (the photo WAS made, without
        // it, and the gap is named: the missing-part rule).
        setState(() {
          _saving = false;
          _saveFailed = false;
          _saveMessage =
              'Saved to your Gallery — look in the album Pictures/Editor'
              '${stickerImageMissing ? '\n$stickerImageMissingPhotoMessage' : ''}';
        });
      } catch (e) {
        // The photo WAS made but could not reach the Gallery: say
        // so with the real reason — and the Share button below
        // still lets the user send the photo out of the app. The
        // sticker gap line rides here too, for the same reason
        // as above.
        if (!mounted) return;
        setState(() {
          _saving = false;
          _saveFailed = true;
          _saveMessage =
              'Your photo was made, but it could not be saved to the '
              'Gallery:\n$e'
              '${stickerImageMissing ? '\n$stickerImageMissingPhotoMessage' : ''}';
        });
      }
    } catch (e) {
      // Building or starting the render failed: real error, plainly.
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveFailed = true;
        _saveMessage = 'Saving failed:\n$e';
      });
    }
  }

  // The "Share photo" flow: hand the last saved photo to the
  // platform share chooser (via MediaSaver). A failure is shown as
  // a snackbar with the real reason — the result box stays untouched.
  Future<void> _shareSaved() async {
    // The saved file to share (null when there is none).
    final path = _lastSavedPath;
    if (path == null) return;
    try {
      // Open the platform share sheet with the photo attached.
      await _mediaSaver.shareImage(path);
    } catch (e) {
      // Sharing failed: say why, briefly.
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not share the photo: $e')),
      );
    }
  }

  // ---- panels ------------------------------------------------------

  // Loads the My Looks shelf from the store into the panel's
  // state. Fire-and-forget from the callers: a failed read leaves
  // the tiles as they were rather than disturbing the editing.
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
  }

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
  // store copies it into the app's own storage — the edit never
  // points at the picker's path), and choose it as the photo's
  // sticker in the same step. The pick goes through the
  // screen's picker seam (see
  // PhotoEditorScreen.stickerImagePicker). A copy that cannot
  // be made names its real reason under the shelf.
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
      // The shelf as it now stands, its outcome line cleared.
      setState(() {
        _myStickers = paths;
        _myStickerMessage = '';
      });
      // The new copy chosen as the photo's sticker — ONE
      // commit, so the choice is one undo step (the copy itself
      // is storage, not an edit).
      _commit(
        _edit.copyWith(
          sticker: _edit.sticker.copyWith(
            emoji: '',
            clearBadge: true,
            imagePath: paths.first,
          ),
        ),
        baseChanged: false,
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
  // sticker is a still). The video editor's route, mirrored.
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
  // the EDIT's sticker, the edit clears it in the same step —
  // one commit — so no edit is left pointing at a copy that is
  // gone.
  Future<void> _deleteMySticker(String storedPath) async {
    // Remove it from the shelf (the store deletes the copy).
    final paths = await _myStickersStore.remove(storedPath);
    if (!mounted) return;
    setState(() => _myStickers = paths);
    // The edit's sticker was this very photo: clear it in the
    // same step (see above).
    if (_edit.sticker.imagePath == storedPath) {
      _commit(
        _edit.copyWith(
          sticker: _edit.sticker.copyWith(clearImage: true),
        ),
        baseChanged: false,
      );
    }
  }

  // The Filters panel's "Save this look" flow: a name dialog
  // (prefilled with the next "My Look N", counting the looks
  // already on the shelf), then the photo's current grade is
  // stored as a recipe on the shelf — the same FilterSettings
  // model the video editor saves, so the look works in both.
  Future<void> _saveCurrentLook() async {
    // The name the dialog suggests: the next number on the shelf.
    final suggested = 'My Look ${_myLooks.length + 1}';
    // The dialog's answer (null = cancelled). The dialog is its
    // own StatefulWidget so its controller dies with the dialog
    // (the video screen's name-dialog habit).
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NamePhotoLookDialog(suggestedName: suggested),
    );
    if (name == null || !mounted) return;
    // A blank name keeps the suggestion — a look is never saved
    // nameless (its tile would have nothing to say).
    final trimmed = name.trim();
    // Save the grade exactly as it stands, and show the new shelf.
    final looks = await _looksStore.addLook(
      trimmed.isEmpty ? suggested : trimmed,
      _edit.filter,
    );
    if (!mounted) return;
    setState(() {
      _myLooks = looks;
      // A save settles the section: any older outcome line goes.
      _lookMessage = '';
    });
  }

  // Applies one saved look to the photo — the whole recipe in ONE
  // undo step (the panel's _commitFilter), with the panel's
  // sliders re-read from the applied look. When the look's LUT
  // file is gone from the phone, the rest of the look is applied
  // and the gap is NAMED under the shelf (never a silent
  // substitute grade).
  void _applySavedLook(SavedLook look) {
    // Whether the look's LUT file is gone (checked before the
    // apply, while the look still names it).
    final lutGone = look.lutFileIsGone;
    // The apply itself: the look, or the look without its LUT.
    _commitFilter(look.settingsToApply);
    // The panel's sliders follow the applied look.
    _syncFilterLocals(_edit.filter);
    setState(() {
      _lookMessage = lutGone
          ? 'This look used a LUT file that is not on this phone '
              'any more — the rest of the look was applied.'
          : '';
    });
  }

  // The My Looks tile's delete flow: a confirm dialog that says
  // plainly what is and is NOT removed — the saved recipe goes;
  // the photo being edited does not change.
  Future<void> _deleteSavedLook(SavedLook look) async {
    // The dialog's answer (null/false = keep).
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this look?'),
        content: Text(
          '“${look.name}” will be removed from My Looks. '
          'This photo is not changed.',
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
  // message line, with the real reason. (The video editor's flow,
  // mirrored — the two shelves are one shelf.)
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
  // cancels (or the platform hands back no path).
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

  // ---- the Edit file row (wave 38) -------------------------------

  // The "Save edit as file" flow: a name dialog (default "My
  // Edit"), then the whole current edit is written out as a
  // small ".editorphoto.json" file in the app's cache folder and
  // handed to the share sheet, so the user can send their edit
  // to another phone or keep it for later. The screen keeps the
  // edit itself — the file is a copy. A failure names itself in
  // the row's message line, with the real reason. (The look
  // share flow's shape, for the whole edit.)
  Future<void> _saveEditAsFile() async {
    // The dialog's answer (null = cancelled). The dialog is its
    // own StatefulWidget so its controller dies with the dialog
    // (the look name dialog's habit).
    final name = await showDialog<String>(
      context: context,
      builder: (_) =>
          const _NamePhotoEditDialog(suggestedName: 'My Edit'),
    );
    if (name == null || !mounted) return;
    // A blank name keeps the default — an edit file is never
    // saved nameless (its file name would have nothing to say).
    final trimmed = name.trim();
    final fileName = trimmed.isEmpty ? 'My Edit' : trimmed;
    try {
      // Write the edit file (the service owns the folder).
      final file = await _editShare.writeShareFile(fileName, _edit);
      if (!mounted) return;
      // Hand the file to the share sheet (the package route).
      await _mediaSaver.shareFile(file.path);
    } on PhotoEditFileException catch (e) {
      // The file could not be written: its own plain words.
      if (!mounted) return;
      setState(() => _editFileMessage = e.message);
    } on MediaSaveException catch (e) {
      // The file was made; only the hand-off failed. Say both
      // halves plainly, with the platform's real reason.
      if (!mounted) return;
      setState(() {
        _editFileMessage = 'The edit file was made, but the share '
            'sheet could not open: ${e.message}';
      });
    }
  }

  // The real edit-file picker: the platform file picker pinned
  // to .json files (an edit file's name ends
  // ".editorphoto.json"). Answers the picked file's path, or
  // null when the user cancels (or the platform hands back no
  // path).
  Future<String?> _pickEditFileFromFiles() async {
    // file_picker: pickFiles returns the chosen files directly
    // (an empty list when the user cancels).
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
    );
    if (files.isEmpty) return null;
    return files.first.path;
  }

  // The "Open an edit file" flow: pick an edit file, read it,
  // and — when it IS an Editor photo edit — lay it over the
  // photo being edited here, replacing the whole edit in one
  // step (the photo itself, its path and size, stays this
  // phone's). The row's result line says what happened in plain
  // words: the applied line, the named gaps when the sender's
  // edit leaned on files that never travel (a LUT, the double
  // exposure's photo — see storage/photo_edit_file.dart), or
  // the one refusal line when the file is not an Editor photo
  // edit.
  Future<void> _openEditFile() async {
    // The pick (the injected picker in tests, the real one here).
    final pick = widget.photoEditFilePicker ?? _pickEditFileFromFiles;
    final path = await pick();
    // Cancelled: nothing to do, nothing to say.
    if (path == null || !mounted) return;
    // Read and parse the file (an unreadable pick parses to
    // null, like a foreign file — one refusal covers both).
    final parsed = await _editShare.readPhotoEditFile(path);
    if (!mounted) return;
    if (parsed == null) {
      setState(() => _editFileMessage = notAPhotoEditFileMessage);
      return;
    }
    // Lay the file's edit over THIS photo: its path and size
    // stay the current photo's; everything else is the file's.
    final applied = parsed.edit.copyWith(
      sourcePath: _edit.sourcePath,
      sourceWidth: _edit.sourceWidth,
      sourceHeight: _edit.sourceHeight,
    );
    _applyWholeEdit(applied);
    // The result line: the gap notes that apply (all can),
    // the plain applied line otherwise.
    final notes = <String>[
      if (parsed.hadExposurePhoto) photoEditFileExposureNote,
      if (parsed.usedLut) photoEditFileLutNote,
      if (parsed.hadStickerPhoto) photoEditFileStickerNote,
    ];
    setState(() {
      _editFileMessage =
          notes.isEmpty ? 'Edit applied.' : notes.join(' ');
    });
  }

  // Replaces the whole edit with [applied] in one step (the
  // Open-an-edit-file flow, and the Edits panel's step removal
  // — wave 47): every panel local re-reads from the new edit —
  // exactly the re-sync a fresh photo performs in
  // _changePhoto, minus the fresh defaults — the stale save
  // result goes away (it belonged to the old edit's render), and
  // the commit remembers the new edit and re-renders the
  // preview with it.
  void _applyWholeEdit(PhotoEdit applied) {
    // The title field follows the applied edit's title.
    _titleController.text = applied.title.text;
    // The Filters panel's sliders follow the applied look.
    _syncFilterLocals(applied.filter);
    // The Fix section's slider follows the applied fix.
    _fltDenoise = applied.fix.denoise.toDouble();
    // The Colour section's sliders follow the applied shelf.
    _syncColourLocals(applied.colour);
    // The Straighten and Double Exposure sliders follow too.
    _turnStraighten = applied.straighten.toDouble();
    _dxOpacity = applied.doubleExposure.opacity.toDouble();
    setState(() {
      // The old save's result belonged to the old edit.
      _saveMessage = '';
      _saveFailed = false;
      _lastSavedPath = null;
      // So did a batch summary, if one was on show.
      _batchMessage = '';
    });
    _commit(applied);
  }

  // The real another-photo picker for Replay: the platform file
  // picker with the image type (the Change photo flow's twin).
  // Answers the picked photo's path, or null when the user
  // cancels (or the platform hands back no path).
  Future<String?> _pickAnotherPhotoFromFiles() async {
    // file_picker: pickFiles returns the chosen files directly
    // (an empty list when the user cancels).
    final files = await FilePicker.pickFiles(type: FileType.image);
    if (files.isEmpty) return null;
    return files.first.path;
  }

  // The "Use this edit on another photo" flow (Replay): pick a
  // different photo, and the edit moves onto it WHOLE — every
  // setting kept, only the photo underneath changes. That is
  // the deliberate opposite of Change photo (which starts a
  // fresh edit): Replay exists to repeat a finished look on the
  // next shot. The double exposure's second photo STAYS: it is
  // part of the edit's look, not of the photo being replaced —
  // the same reason the title and sticker stay. The preview
  // restarts from the plain new photo and re-renders with the
  // edit, and the remembered save now holds the edit on its new
  // photo.
  Future<void> _replayOnAnotherPhoto() async {
    // The pick (the injected picker in tests, the real one here).
    final pick = widget.anotherPhotoPicker ?? _pickAnotherPhotoFromFiles;
    final path = await pick();
    // Cancelled: nothing to do, nothing to say.
    if (path == null || !mounted) return;
    // The new photo's displayed size, for the canvas maths.
    final size = await decodePhotoSize(path);
    if (!mounted) return;
    // The same edit on the new photo: only the base identity —
    // path and size — changes; every setting rides along.
    final next = _edit.copyWith(
      sourcePath: path,
      sourceWidth: size?.width.round() ?? 0,
      sourceHeight: size?.height.round() ?? 0,
    );
    setState(() {
      // The preview restarts from the plain new photo (the
      // graded render lands over it), and the old save's result
      // goes away — it was a render of the old photo.
      _baseFile = File(path);
      _baseSize = size;
      _saveMessage = '';
      _saveFailed = false;
      _lastSavedPath = null;
      _editFileMessage = 'Same edit, new photo.';
      // A batch summary on show belonged to the old photo.
      _batchMessage = '';
    });
    _commit(next);
  }

  // The real many-photos picker for the batch: the platform
  // file picker with the image type — file_picker 13.x returns
  // the chosen files directly and lets the user pick several
  // at once (the Add Video flow's standing behaviour). Answers
  // the picked photos' paths — a pick with no usable path (a
  // platform that streams bytes) is skipped, and an empty
  // answer means the user cancelled.
  Future<List<String>> _pickManyPhotosFromFiles() async {
    // file_picker with the image type, several at once.
    final files = await FilePicker.pickFiles(type: FileType.image);
    // The usable paths, in pick order.
    return [
      for (final file in files)
        if (file.path != null) file.path!,
    ];
  }

  // The "Use this edit on many photos" flow (wave 42): pick a
  // handful of photos, and the CURRENT edit — exactly what the
  // preview shows — is rendered onto each one in turn and
  // saved to the Gallery under the photo's own name plus
  // " (Editor)". The batch panel (below) speaks the progress
  // ("Photo 2 of 5…") and the final tally; a photo that fails
  // is named there and never stops the rest; Cancel stops
  // after the photo already rendering. The batch NEVER commits
  // anything: the remembered edit and this session stay exactly
  // as they were — the runner is handed no store, by design
  // (engine/photo_batch.dart).
  Future<void> _useEditOnManyPhotos() async {
    // The picks (the injected picker in tests, the real one
    // here).
    final pick = widget.manyPhotosPicker ?? _pickManyPhotosFromFiles;
    final paths = await pick();
    // Cancelled (or nothing usable picked): nothing to do.
    if (paths.isEmpty || !mounted) return;
    // Measure each photo (the canvas maths needs its size —
    // the Replay flow's measure, per photo). An unreadable
    // photo measures null and renders at its own shape.
    final targets = <PhotoBatchTarget>[];
    for (final path in paths) {
      final size = await decodePhotoSize(path);
      if (!mounted) return;
      targets.add(PhotoBatchTarget(
        path: path,
        width: size?.width.round() ?? 0,
        height: size?.height.round() ?? 0,
      ));
    }
    // The batch edit: the edit exactly as it stands now. It is
    // captured, never committed — the session's edit does not
    // move while the batch runs.
    final baseEdit = _edit;
    // The run's total, as the progress line will speak it (the
    // cap trims the tail — the runner counts the trim for the
    // summary).
    final total =
        targets.length > photoBatchCap ? photoBatchCap : targets.length;
    setState(() {
      _batching = true;
      _batchCancelRequested = false;
      _batchMessage = '';
      _batchFailed = false;
      _batchProgress = 'Photo 1 of $total…';
      // The batch panel takes the panel area over.
      _openTool = null;
    });
    // Run the batch through the shared render core and the
    // Gallery saver — the runner owns the order, the names,
    // the failures and the tally.
    final runner = PhotoBatchRunner(
      renderOne: _renderOneForBatch,
      saveOne: (outputPath, displayName) =>
          _mediaSaver.saveImageToGallery(outputPath, displayName),
    );
    final summary = await runner.run(
      baseEdit: baseEdit,
      targets: targets,
      onProgress: (current, count) {
        if (!mounted) return;
        setState(() => _batchProgress = 'Photo $current of $count…');
      },
      shouldCancel: () => _batchCancelRequested,
    );
    if (!mounted) return;
    // The final word: the trim line first when the cap took
    // some picks away, then the tally (its failures named).
    setState(() {
      _batching = false;
      _batchProgress = '';
      _batchFailed = summary.failedNames.isNotEmpty;
      _batchMessage = [
        if (summary.trimmedCount > 0) photoBatchTrimmedLine,
        summary.summaryLine,
      ].join('\n');
    });
  }

  // Opens a tool's panel, or closes it when the same tool is
  // tapped again — the video editor's one-tap-on, one-tap-off.
  void _toggleTool(_PhotoTool tool) {
    setState(() {
      _openTool = _openTool == tool ? null : tool;
      // Opening Filters: start its sliders from the stored look.
      if (_openTool == _PhotoTool.filters) {
        _syncFilterLocals(_edit.filter);
        // The Double Exposure section's opacity slider starts
        // from the stored choice too.
        _dxOpacity = _edit.doubleExposure.opacity.toDouble();
        // And refresh the My Looks shelf — so looks saved in the
        // video editor since this screen opened are here too.
        unawaited(_loadMyLooks());
      }
      // Opening Turn: start the Straighten slider from the
      // stored angle.
      if (_openTool == _PhotoTool.turn) {
        _turnStraighten = _edit.straighten.toDouble();
      }
      // Opening Text: load the field from the stored title.
      if (_openTool == _PhotoTool.text) {
        _titleController.text = _edit.title.text;
      }
      // Opening Text or Size: refresh the My Brand kit — its
      // chips and swatches live in those two panels, and the kit
      // may have changed since this screen opened.
      if (_openTool == _PhotoTool.text || _openTool == _PhotoTool.size) {
        unawaited(_loadBrandKit());
      }
    });
  }

  // Which panel should be visible right now: the Save panel
  // whenever a save is running or has spoken, the Batch panel
  // whenever a batch is running or has spoken, otherwise the
  // user's open tool (possibly none).
  _PhotoTool? _panelToShow() {
    if (_saving || _saveMessage.isNotEmpty) return null;
    if (_showBatchPanel) return null;
    return _openTool;
  }

  // True when the Save panel (progress / result) should show.
  bool get _showSavePanel => _saving || _saveMessage.isNotEmpty;

  // True when the Batch panel (progress / summary) should show.
  bool get _showBatchPanel => _batching || _batchMessage.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        // Back: returns to wherever this screen was pushed from
        // (the shell). The edit is already saved (every change
        // writes through), so leaving needs no confirmation.
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: _saving || _batching
              ? null
              : (widget.onClose ??
                  () => Navigator.of(context).pop()),
        ),
        // The screen's name: this is the photo half of the app.
        title: const Text('Photo'),
        actions: [
          // Save, always visible at the top-right — the video
          // header's Export pill's twin, wearing the same cyan
          // gradient (wave 28).
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: GradientPillButton(
              label: 'Save',
              // A key so tests can press the very button.
              buttonKey: const ValueKey<String>('photo-save'),
              onPressed: _saving || _batching ? null : _save,
            ),
          ),
        ],
      ),
      // The fixed photo-editor column: no page scrolling, ever.
      body: Column(
        children: [
          // 1. Preview (flexible — takes whatever height is left).
          Expanded(child: _buildPreviewArea()),
          // 2. The info row: the photo's name + Change photo.
          _buildInfoRow(),
          // 2b. The Edit file row (wave 38): the whole edit as a
          // file, an edit file opened onto this photo, Replay,
          // and the batch (wave 42). It shows only while NO
          // panel is open: the fixed column has no spare height
          // beside a tall panel on a small screen (the fit tests
          // prove it), and the row is a menu, not a tool — it
          // returns when the panel closes.
          if (!_showSavePanel && !_showBatchPanel && _panelToShow() == null)
            _buildEditFileRow(),
          // 3. The open tool's panel, the Save panel while a
          // save is running / has a result to show, or the Batch
          // panel while a batch runs / has its summary to show.
          if (_showSavePanel)
            _buildPanelFrame(_buildSavePanel())
          else if (_showBatchPanel)
            _buildPanelFrame(_buildBatchPanel())
          else if (_panelToShow() != null)
            _buildPanelFrame(_buildPanel(_panelToShow()!)),
          // 4. The tool line, fixed at the bottom.
          _buildToolLine(),
        ],
      ),
    );
  }

  // The preview area: the on-show picture (graded when a render
  // has landed, the plain photo until then) letterboxed into the
  // area, with the title and sticker PNGs laid over it at the
  // export's own placements. Over the area stand the wave-56
  // Before/After controls: the hold button (bottom-right) and,
  // while the all-rested original is on show, its tag — the
  // overlays rest with the rest of the edit while it stands,
  // because words and a sticker ARE edits.
  Widget _buildPreviewArea() {
    // While the original stands, IT is the picture on show, at
    // its own measured size; the graded picture and its size
    // return the moment the hold ends.
    final showingOriginal = _showingOriginal;
    final base = showingOriginal ? _compareFile : _baseFile;
    final size =
        showingOriginal ? (_compareSize ?? _baseSize) : _baseSize;
    return Stack(
      fit: StackFit.expand,
      children: [
        Container(
          // The preview sits on black, like the video preview.
          color: Colors.black,
          child: Center(
            child: base == null
                // No picture at all (cannot happen — the screen
                // opens with a photo): a plain icon rather than
                // a crash.
                ? const Icon(Icons.photo_outlined,
                    size: 64, color: Colors.white24)
                : (size == null || size.width <= 0 || size.height <= 0)
                    // Size not measured yet: show the picture
                    // plainly; the shape and overlays arrive with
                    // the measure.
                    ? Image.file(
                        base,
                        errorBuilder: (_, _, _) => const Icon(
                          Icons.photo_outlined,
                          size: 64,
                          color: Colors.white24,
                        ),
                      )
                    // The shaped preview: the picture fills its
                    // own aspect box, and the overlays are placed
                    // over exactly that box.
                    : AspectRatio(
                        aspectRatio: size.width / size.height,
                        child: LayoutBuilder(
                          builder: (context, constraints) => Stack(
                            fit: StackFit.expand,
                            children: [
                              // The picture itself.
                              Image.file(
                                base,
                                fit: BoxFit.fill,
                                errorBuilder: (_, _, _) =>
                                    const ColoredBox(
                                  color: Colors.black,
                                ),
                              ),
                              // The title, when one is drawn —
                              // and the edit is on show: while
                              // the original stands, the words
                              // rest with the rest of the edit.
                              if (!showingOriginal &&
                                  _titlePng != null &&
                                  _titlePngSize != null)
                                _overlayPositioned(
                                  png: _titlePng!,
                                  pngSize: _titlePngSize!,
                                  position: _edit.title.position,
                                  stackW: constraints.maxWidth,
                                  stackH: constraints.maxHeight,
                                  fullWidth: true,
                                ),
                              // The sticker, when one is drawn —
                              // rested while the original stands,
                              // like the title.
                              if (!showingOriginal &&
                                  _stickerPng != null &&
                                  _stickerPngSize != null)
                                _overlayPositioned(
                                  png: _stickerPng!,
                                  pngSize: _stickerPngSize!,
                                  position: _edit.sticker.position,
                                  stackW: constraints.maxWidth,
                                  stackH: constraints.maxHeight,
                                  fullWidth: false,
                                ),
                            ],
                          ),
                        ),
                      ),
          ),
        ),
        // The Original tag, standing only while the original
        // picture is on show.
        if (showingOriginal)
          const Positioned(
            left: 12,
            top: 12,
            child: OriginalTag(),
          ),
        // The hold button, bottom-right over the preview.
        Positioned(
          right: 12,
          bottom: 12,
          child: HoldOriginalButton(
            // A key so tests can hold the very button.
            buttonKey: const ValueKey<String>('photo-compare-hold'),
            held: _compareHeld,
            onHoldStart: _holdCompareStart,
            onHoldEnd: _holdCompareEnd,
          ),
        ),
      ],
    );
  }

  // One overlay PNG placed over the preview stack, mirroring the
  // export's placement maths: centred horizontally; its top edge
  // 6% of the frame height down for Top, centred for Center, its
  // bottom edge 6% up from the frame's bottom for Bottom. The
  // title PNG spans the whole frame width ([fullWidth]); the
  // sticker keeps its drawn share of the frame's width.
  Widget _overlayPositioned({
    required File png,
    required Size pngSize,
    required TitlePosition position,
    required double stackW,
    required double stackH,
    required bool fullWidth,
  }) {
    // The width the PNG is shown at: the whole frame for the
    // title; for the sticker, its pixel share of the base
    // picture's width, scaled to the stack.
    final baseWidth = _baseSize?.width ?? pngSize.width;
    final displayW =
        fullWidth ? stackW : stackW * (pngSize.width / baseWidth);
    // Its height follows from its own shape.
    final displayH = displayW * pngSize.height / pngSize.width;
    // Centred horizontally, like the export's overlay.
    final left = (stackW - displayW) / 2;
    // The top edge for the chosen position (the export's 6% rule).
    final top = switch (position) {
      TitlePosition.top => stackH * 0.06,
      TitlePosition.center => (stackH - displayH) / 2,
      TitlePosition.bottom => stackH - displayH - stackH * 0.06,
    };
    return Positioned(
      left: left,
      top: top,
      width: displayW,
      height: displayH,
      child: Image.file(
        png,
        fit: BoxFit.fill,
        // A PNG that cannot decode simply does not show.
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
  }

  // The info row under the preview: the photo's file name (never
  // the full path) and the Change photo button.
  Widget _buildInfoRow() {
    // The photo's plain file name: the last path segment, on
    // either separator (Android '/', Windows '\').
    final name =
        _edit.sourcePath.replaceAll('\\', '/').split('/').last;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      child: Row(
        children: [
          // The name, taking the row's slack.
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                color: Theme.of(context)
                    .colorScheme
                    .onSurface
                    .withValues(alpha: 0.7),
              ),
            ),
          ),
          // Change photo: pick a different picture (fresh edit).
          TextButton(
            onPressed: _saving || _batching ? null : _changePhoto,
            child: const Text('Change photo'),
          ),
        ],
      ),
    );
  }

  // The Edit file row (wave 38), directly under the info row —
  // its natural home: the info row is where the screen's
  // whole-edit actions already live (Change photo), and these
  // four are the same kind of act, about the edit as a whole
  // rather than any one tool. Four quiet text buttons (they
  // wrap onto a second line on a narrow phone rather than
  // squeezing), with the row's result line under them when one
  // of the flows has spoken. (The batch's own progress and
  // summary live in its panel, not in this line.)
  Widget _buildEditFileRow() {
    // One COMPACT style for all four buttons (shrink-wrapped,
    // 30px tall): the photo editor's fixed column was already
    // near the small-screen limit with a tall panel open, and
    // this row must not push it over.
    final style = TextButton.styleFrom(
      minimumSize: const Size(0, 30),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: const TextStyle(fontSize: 12.5),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            children: [
              // Save the whole edit out as a sendable file.
              TextButton(
                key: const ValueKey<String>('save-edit-as-file'),
                style: style,
                onPressed: _saving ? null : _saveEditAsFile,
                child: const Text('Save edit as file'),
              ),
              // Open an edit file onto this photo.
              TextButton(
                key: const ValueKey<String>('open-edit-file'),
                style: style,
                onPressed: _saving ? null : _openEditFile,
                child: const Text('Open an edit file'),
              ),
              // Replay: this same edit on another photo.
              TextButton(
                key: const ValueKey<String>('use-edit-on-another-photo'),
                style: style,
                onPressed: _saving ? null : _replayOnAnotherPhoto,
                child: const Text('Use this edit on another photo'),
              ),
              // Batch: this same edit on MANY photos at once —
              // each rendered and saved to the Gallery in turn
              // (its progress and tally live in the Batch panel).
              TextButton(
                key: const ValueKey<String>('use-edit-on-many-photos'),
                style: style,
                onPressed: _saving ? null : _useEditOnManyPhotos,
                child: const Text('Use this edit on many photos'),
              ),
              // Person Cutout (wave 73): keep the person in
              // this photo, replace the background — read on
              // the phone itself, nothing uploaded. It is a
              // whole-edit act like this row's others: the
              // edit ends up standing on the cutout file (the
              // original photo is never changed). Its sheet
              // carries the choice, progress and Cancel; its
              // outcome line stands under the row.
              TextButton(
                key: const ValueKey<String>('photo-person-cutout'),
                style: style,
                onPressed:
                    _saving || _batching || _cutoutBusy
                        ? null
                        : _openPhotoCutoutSheet,
                child: const Text('Person Cutout'),
              ),
            ],
          ),
          // The outcome line: what the last of the file / replay
          // flows did, in plain words (the My Looks message's
          // style).
          if (_editFileMessage.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 12, bottom: 2),
              child: Text(
                _editFileMessage,
                key: const ValueKey<String>('edit-file-message'),
                style: const TextStyle(fontSize: 12),
              ),
            ),
          // The Person Cutout flow's outcome line (wave 73):
          // the made line, the cancelled line, or the
          // refusal/failure's own words.
          if (_cutoutMessage.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 12, bottom: 2),
              child: Text(
                _cutoutMessage,
                key: const ValueKey<String>('photo-cutout-message'),
                style: const TextStyle(fontSize: 12),
              ),
            ),
          // While a still bake runs, its standing line (the
          // sheet carries the live progress; this is the
          // row's own guard made visible).
          if (_cutoutBusy)
            const Padding(
              padding: EdgeInsets.only(left: 12, bottom: 2),
              child: Text(
                'Making the cutout\u2026',
                style: TextStyle(fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  // The panel frame: the surface band every panel sits in (the
  // video editor's panel container, unchanged).
  Widget _buildPanelFrame(Widget child) {
    return Container(
      // A surface band that clearly belongs to the tool line below.
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
      ),
      child: child,
    );
  }

  // A panel header row: the tool's name and a close button (the
  // Save panel's header passes no close — it closes itself when
  // the next tool opens or a new save starts).
  Widget _panelHeader(String title, {bool closable = true}) {
    return Row(
      children: [
        // The panel's title.
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const Spacer(),
        // Close: hide this panel, keep everything else as it is.
        if (closable)
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Close',
            onPressed: () => setState(() => _openTool = null),
          ),
      ],
    );
  }

  // The open tool's panel content.
  Widget _buildPanel(_PhotoTool tool) {
    return switch (tool) {
      _PhotoTool.filters => _buildFiltersPanel(),
      _PhotoTool.text => _buildTextPanel(),
      _PhotoTool.sticker => _buildStickerPanel(),
      _PhotoTool.size => _buildSizePanel(),
      _PhotoTool.turn => _buildTurnPanel(),
      _PhotoTool.frame => _buildFramePanel(),
      _PhotoTool.edits => _buildEditsPanel(),
    };
  }

  // The Edits panel (wave 47): the current edit's applied
  // steps as a list — every change the picture carries, in the
  // order the export applies them (the chain's own order, read
  // from models/photo_edit_steps.dart) — each row with an eye
  // that rests the step and a ✕ that takes it off. Resting
  // keeps the step's values saved (the preview and the Save
  // skip it until the eye opens again); removing puts its
  // values back to neutral for good — this editor has no Undo,
  // and the panel's small print says so before anyone taps.
  // An edit carrying nothing shows one quiet line instead.
  Widget _buildEditsPanel() {
    // The steps as they stand: names and order from the model.
    final steps = photoEditSteps(_edit);
    // The capped height, the same maths as the other panels.
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('photo-edits-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Edits'),
            // How the list works, in one plain breath — the
            // eye's promise and the ✕'s finality both up front.
            const Text(
              'Your changes, in the order they are applied. '
              'The eye rests a change — it stays saved, just '
              'not used. ✕ takes a change off for good.',
              style: TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 4),
            // Nothing applied: the one quiet line.
            if (steps.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'No edits yet — your changes will be listed here.',
                  key: ValueKey<String>('photo-edits-empty'),
                  style: TextStyle(fontSize: 13),
                ),
              )
            else
              for (final entry in steps) _buildEditStepRow(entry),
          ],
        ),
      ),
    );
  }

  // One Edits-list row: the step's name (dimmed while its eye
  // is shut, like a rested layer), the eye button, and the
  // remove button.
  Widget _buildEditStepRow(({PhotoEditStep step, String label}) entry) {
    // Whether this step is currently rested.
    final off = _edit.isStepDisabled(entry.step);
    return Row(
      // A key so tests can address the row directly.
      key: ValueKey<String>('photo-edit-step-${entry.step.name}'),
      children: [
        // The step's name, taking the row's slack.
        Expanded(
          child: Text(
            entry.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              color: off ? Colors.white38 : null,
            ),
          ),
        ),
        // The eye: rests the step, or wakes it again. The
        // step's values are never touched either way — waking
        // restores the step exactly.
        IconButton(
          key: ValueKey<String>(
              'photo-edit-step-eye-${entry.step.name}'),
          icon: Icon(off ? Icons.visibility_off : Icons.visibility),
          tooltip: off ? 'Use this change again' : 'Rest this change',
          onPressed: () => _toggleStepEye(entry.step),
        ),
        // Remove: the step's values go back to neutral, for
        // good (no Undo in this editor — the panel's small
        // print above says so).
        IconButton(
          key: ValueKey<String>(
              'photo-edit-step-remove-${entry.step.name}'),
          icon: const Icon(Icons.close),
          tooltip: 'Take this change off',
          onPressed: () => _removeStep(entry.step),
        ),
      ],
    );
  }

  // Rests a step, or wakes it again (the Edits panel's eye):
  // ONLY the edit's shut-eye set changes — the step's values
  // stay exactly as they are, so waking restores the step
  // exactly. The commit re-renders the preview (the overlays
  // ride on it, as always) and remembers the new set, so the
  // eyes survive leaving and coming back.
  void _toggleStepEye(PhotoEditStep step) {
    // The set as it will stand: the step out of it when it was
    // in, into it when it was not.
    final next = {..._edit.disabledSteps};
    if (!next.remove(step)) next.add(step);
    _commit(_edit.copyWith(disabledSteps: next));
  }

  // Takes one step off for good (the Edits panel's ✕): the
  // step's values go back to neutral AND its eye entry goes
  // with them (a step applied again later starts awake). The
  // whole-edit apply re-syncs every panel's local values from
  // the new edit, exactly as opening an edit file does — a
  // removed Brightness must not linger on the Filters panel's
  // slider, nor removed words in the Text panel's field.
  void _removeStep(PhotoEditStep step) {
    // The step neutralized, its eye entry dropped.
    final next = photoEditStepNeutralized(_edit, step).copyWith(
      disabledSteps: {..._edit.disabledSteps}..remove(step),
    );
    _applyWholeEdit(next);
  }

  // The Filters panel's Fix section, at the panel's TOP — the
  // video panel's section with ONE honest difference: there is
  // no flicker switch here, because a still photo has no flicker
  // to fix (the model's flag exists on the edit but the photo
  // chain never reads it). Denoise and Auto light & colour, each
  // landing as one change, like the rest of the panel.
  Widget _buildFixSection() {
    // The fix currently stored on the edit.
    final fix = _edit.fix;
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
        // Denoise: grain and speckle softened by the model's
        // stills hqdn3d chain. The slider moves the local value
        // freely; the dose lands in the edit (as an int) when
        // the finger lifts.
        _filterSlider(
          label: 'Denoise',
          value: _fltDenoise,
          min: FixSettings.denoiseMin.toDouble(),
          max: FixSettings.denoiseMax.toDouble(),
          divisions: 100,
          format: (v) => '${v.round()}',
          onChanged: (v) => setState(() => _fltDenoise = v),
          onChangeEnd: (v) =>
              _commitFix(fix.copyWith(denoise: v.round())),
        ),
        // Auto light & colour: the normalize stage, with the
        // same small print as the video panel's.
        Row(
          children: [
            const Expanded(child: Text('Auto light & colour')),
            Switch(
              value: fix.autoLight,
              onChanged: (v) => _commitFix(fix.copyWith(autoLight: v)),
            ),
          ],
        ),
        const Text(
          'Balances dark and bright on its own. It looks at each '
          'picture and stretches the light to fit.',
          style: TextStyle(fontSize: 12),
        ),
        // Air between the Fix section and the preset library.
        const SizedBox(height: 14),
      ],
    );
  }

  // The Filters panel: the SAME visual library as the video
  // editor's — the Fix section first (its own builder, above),
  // then a 3-column grid of preset tiles (each tile is this
  // photo with that preset applied, rendered by the photo preview
  // service; the first tile is None) plus the LUT slot as the LAST
  // tile ("Add LUT" until one is loaded, then the LUT's own tile),
  // then the Intensity slider (while a grade is chosen — preset
  // or LUT) and the eleven adjustment sliders, then the Colour
  // section (the deep-colour shelf), and LAST the Double Exposure
  // section (its own builder, below), in
  // a height-capped scroll view like the video panel's. (This
  // panel reached parity with the video panel in wave 4: the LUT
  // tile and the Highlights / Shadows / Tint sliders are the same
  // ones, over the same shared FilterSettings.)
  Widget _buildFiltersPanel() {
    // The look currently stored on the edit (the tiles read it
    // directly; the sliders read the local drag values).
    final look = _edit.filter;
    // The theme accent, used to outline the applied preset tile.
    final accent = Theme.of(context).colorScheme.primary;
    // The most height the panel content may take: the screen
    // minus the fixed chrome, with a floor — the video panels'
    // maths, unchanged.
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('photo-filters-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Filters'),
            // The Fix section FIRST: fixes clean the picture
            // before any look is laid over it — the video panel's
            // order, and this panel's.
            _buildFixSection(),
            // The preset library: one tile per grade, 3 to a row,
            // plus ONE more tile after them — the LUT slot. The
            // grid itself never scrolls — the panel's capped
            // scroll view above does all the moving.
            SizedBox(
              // A key so tests can address the library directly.
              key: const ValueKey<String>('photo-filter-presets'),
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate:
                    const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  // Square tiles, like the video library's.
                  childAspectRatio: 1,
                ),
                itemCount: VideoFilterPreset.values.length + 1,
                itemBuilder: (context, index) {
                  // The last tile is the LUT slot, not a preset.
                  if (index == VideoFilterPreset.values.length) {
                    return _PhotoLutTile(
                      edit: _edit,
                      previews: _previews,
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
                  return _PhotoFilterTile(
                    preset: preset,
                    edit: _edit,
                    previews: _previews,
                    // A preset tile is the applied grade only when
                    // no LUT holds the slot (the two are exclusive).
                    isSelected: !look.hasLut && preset == look.preset,
                    accent: accent,
                    onTap: () {
                      if (preset == VideoFilterPreset.none) {
                        // The None tile clears the whole grade:
                        // preset or LUT, AND intensity, one change.
                        _commitFilter(
                          look.copyWith(
                            preset: VideoFilterPreset.none,
                            intensity: 1,
                            clearLut: true,
                          ),
                        );
                        _fltIntensity = 100;
                      } else {
                        // Apply the preset, clearing any LUT (the
                        // grade slot holds ONE source). The
                        // intensity slider follows the stored value.
                        _commitFilter(look.copyWith(
                          preset: preset,
                          clearLut: true,
                        ));
                        _fltIntensity = _edit.filter.intensity * 100;
                      }
                    },
                  );
                },
              ),
            ),
            // My Looks: the user's own saved grades, under the
            // preset library (its own builder, below).
            _buildMyLooksSection(look: look, accent: accent),
            // Intensity: how strongly the chosen grade applies.
            // Only shown while a graded branch exists (preset or
            // LUT, or a Character dose) — with no branch there is
            // nothing for it to strengthen.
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
                onChangeEnd: (v) =>
                    _commitFilter(_edit.filter.copyWith(intensity: v / 100)),
              ),
            ],
            // Character: the second dose beside Intensity — the
            // fixed fade + contrast-tilt + grain bundle inside
            // the grade, at parity with the video panel. Always
            // shown: on its own it IS a look.
            _filterSlider(
              label: 'Character',
              value: _fltCharacter,
              min: 0,
              max: 100,
              divisions: 100,
              format: (v) => '${v.round()}%',
              onChanged: (v) => setState(() => _fltCharacter = v),
              onChangeEnd: (v) =>
                  _commitFilter(_edit.filter.copyWith(character: v / 100)),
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
              onChangeEnd: (v) => _commitFilter(
                  _edit.filter.copyWith(brightness: v)),
            ),
            // Contrast slider row (0.7..1.5, neutral 1).
            _filterSlider(
              label: 'Contrast',
              value: _fltContrast,
              min: FilterSettings.contrastMin,
              max: FilterSettings.contrastMax,
              divisions: 80,
              onChanged: (v) => setState(() => _fltContrast = v),
              onChangeEnd: (v) =>
                  _commitFilter(_edit.filter.copyWith(contrast: v)),
            ),
            // Saturation slider row (0..2, neutral 1).
            _filterSlider(
              label: 'Saturation',
              value: _fltSaturation,
              min: FilterSettings.saturationMin,
              max: FilterSettings.saturationMax,
              divisions: 200,
              onChanged: (v) => setState(() => _fltSaturation = v),
              onChangeEnd: (v) => _commitFilter(
                  _edit.filter.copyWith(saturation: v)),
            ),
            // Highlights slider row (-100..100, neutral 0): the
            // bright end of the tone curve (wave-3 colour depth,
            // at parity with the video panel).
            _filterSlider(
              label: 'Highlights',
              value: _fltHighlights,
              min: FilterSettings.highlightsMin,
              max: FilterSettings.highlightsMax,
              divisions: 200,
              format: (v) => '${v.round()}',
              onChanged: (v) => setState(() => _fltHighlights = v),
              onChangeEnd: (v) => _commitFilter(
                  _edit.filter.copyWith(highlights: v)),
            ),
            // Shadows slider row (-100..100, neutral 0): the dark
            // end of the same tone curve.
            _filterSlider(
              label: 'Shadows',
              value: _fltShadows,
              min: FilterSettings.shadowsMin,
              max: FilterSettings.shadowsMax,
              divisions: 200,
              format: (v) => '${v.round()}',
              onChanged: (v) => setState(() => _fltShadows = v),
              onChangeEnd: (v) =>
                  _commitFilter(_edit.filter.copyWith(shadows: v)),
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
                  _commitFilter(_edit.filter.copyWith(sharpen: v)),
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
              onChangeEnd: (v) =>
                  _commitFilter(_edit.filter.copyWith(warmth: v)),
            ),
            // Tint slider row (-100 green .. +100 magenta,
            // neutral 0): the green–magenta balance, after Warmth
            // like the video panel.
            _filterSlider(
              label: 'Tint',
              value: _fltTint,
              min: FilterSettings.tintMin,
              max: FilterSettings.tintMax,
              divisions: 200,
              format: (v) => '${v.round()}',
              onChanged: (v) => setState(() => _fltTint = v),
              onChangeEnd: (v) =>
                  _commitFilter(_edit.filter.copyWith(tint: v)),
            ),
            // The Levels trio (wave 22), at parity with the video
            // panel: the shared model's curves remap, compiled by
            // the same adjust chain the photo export already uses.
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
              onChangeEnd: (v) => _commitFilter(
                  _edit.filter.copyWith(blackPoint: v.round())),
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
              onChangeEnd: (v) => _commitFilter(
                  _edit.filter.copyWith(midtones: v.round())),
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
              onChangeEnd: (v) => _commitFilter(
                  _edit.filter.copyWith(whitePoint: v.round())),
            ),
            // Reset: sliders back to neutral; greyed out when they
            // already are. The GRADE stays — preset or LUT alike
            // (the reset is a copyWith over the stored look, so a
            // loaded LUT survives it, exactly as a preset does).
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: look.adjustIsNeutral
                    ? null
                    : () {
                        // The stored look resets, and the local
                        // drag values follow it.
                        _commitFilter(look.copyWith(
                          brightness: 0,
                          contrast: 1,
                          saturation: 1,
                          highlights: 0,
                          shadows: 0,
                          sharpen: 0,
                          warmth: 0,
                          tint: 0,
                          blackPoint: 0,
                          midtones: 0,
                          whitePoint: 0,
                        ));
                        _syncFilterLocals(_edit.filter);
                      },
                child: const Text('Reset sliders'),
              ),
            ),
            // The Colour section: the deep-colour shelf (its
            // own builder, below).
            _buildColourSection(),
            // The Double Exposure section, LAST in the panel —
            // its blend is spliced last in the chain too, over
            // the finished picture (its own builder, below).
            _buildDoubleExposureSection(),
          ],
        ),
      ),
    );
  }

  // One Colour section slider row: the name (with an optional
  // colour dot before it — the Colour Mix bands wear theirs),
  // the slider, and the live value. The label slot is a touch
  // wider than _filterSlider's because the grading axes carry
  // two-part names ("Green–Magenta"), and the name prints a step
  // smaller so those names fit the slot.
  Widget _colourSlider({
    required String label,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
    required ValueChanged<double> onChangeEnd,
    Color? dot,
  }) {
    return Row(
      children: [
        // The control's name (and its colour dot), fixed width
        // so the section's sliders line up.
        SizedBox(
          width: 108,
          child: Row(
            children: [
              // The band's colour dot, when this row has one.
              if (dot != null) ...[
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: dot,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
              ],
              // The name itself.
              Flexible(
                child: Text(
                  label,
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ],
          ),
        ),
        // The slider itself, taking the middle of the row.
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
          ),
        ),
        // The live value, a plain whole number.
        SizedBox(
          width: 44,
          child: Text(
            '${value.round()}',
            textAlign: TextAlign.right,
          ),
        ),
      ],
    );
  }

  // The dot colour a Colour Mix band wears in the panel — the
  // band's own colour, so the row reads at a glance.
  Color _bandDot(ColourMixBand band) {
    return switch (band) {
      ColourMixBand.reds => const Color(0xFFE53935),
      ColourMixBand.yellows => const Color(0xFFFDD835),
      ColourMixBand.greens => const Color(0xFF43A047),
      ColourMixBand.cyans => const Color(0xFF00ACC1),
      ColourMixBand.blues => const Color(0xFF1E88E5),
      ColourMixBand.magentas => const Color(0xFFD81B60),
    };
  }

  // The Filters panel's Colour section, LAST in the panel — the
  // panel order law: the Fix cleans first, the look grades, and
  // the deep colour work finishes (in the chain it is spliced
  // onto the final frame, after the look). Vibrance first, then
  // the Colour Mix (one saturation per colour), then the Colour
  // Grading (a cast per tonal range), then the Grain and
  // Vignette amounts. Every slider lands as one commit when the
  // finger lifts, like the rest of the panel, and Reset colour
  // shows only while the shelf is off its defaults. (The range
  // groups are named Dark/Middle/Bright parts — plain words that
  // also keep them distinct from the adjust sliders' Shadows and
  // Highlights rows above.)
  Widget _buildColourSection() {
    // The shelf currently stored on the edit (the sliders read
    // the local drag values; the commits build from this).
    final colour = _edit.colour;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Air between the look's sliders and this section.
        const SizedBox(height: 14),
        // The section's title, in the Fix section's style.
        const Text(
          'Colour',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        // What the section is, in one plain line — including the
        // order law: this work runs last.
        const Text(
          'The fine colour work. It runs after the filter and '
          'the fix, on the finished picture.',
          style: TextStyle(fontSize: 12),
        ),
        const SizedBox(height: 4),
        // Vibrance: saturation that favours the quiet colours.
        _colourSlider(
          label: 'Vibrance',
          value: _clrVibrance,
          min: PhotoColourSettings.doseMin.toDouble(),
          max: PhotoColourSettings.doseMax.toDouble(),
          divisions: 200,
          onChanged: (v) => setState(() => _clrVibrance = v),
          onChangeEnd: (v) =>
              _commitColour(colour.copyWith(vibrance: v.round())),
        ),
        // The Colour Mix: one saturation slider per colour band.
        const SizedBox(height: 10),
        const Text(
          'Colour Mix',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        const Text(
          'How strong each colour is. One colour moves; the '
          'others stay put.',
          style: TextStyle(fontSize: 12),
        ),
        // One row per band, in the model's band order, each
        // wearing its colour dot.
        for (final band in ColourMixBand.values)
          _colourSlider(
            label: band.label,
            dot: _bandDot(band),
            value: _clrMix[band]!,
            min: PhotoColourSettings.doseMin.toDouble(),
            max: PhotoColourSettings.doseMax.toDouble(),
            divisions: 200,
            onChanged: (v) => setState(() => _clrMix[band] = v),
            onChangeEnd: (v) =>
                _commitColour(colour.withMixDose(band, v.round())),
          ),
        // The Colour Grading: a cast per tonal range.
        const SizedBox(height: 10),
        const Text(
          'Colour Grading',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        const Text(
          'A colour cast for the dark, middle and bright parts, '
          'separately. Warm–Cool slides blue to red; '
          'Green–Magenta slides green to pink.',
          style: TextStyle(fontSize: 12),
        ),
        // Dark parts: the shadows range's two axes.
        const SizedBox(height: 6),
        const Text(
          'Dark parts',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        _colourSlider(
          label: 'Warm–Cool',
          value: _clrShadowsWarmth,
          min: PhotoColourSettings.doseMin.toDouble(),
          max: PhotoColourSettings.doseMax.toDouble(),
          divisions: 200,
          onChanged: (v) => setState(() => _clrShadowsWarmth = v),
          onChangeEnd: (v) => _commitColour(
              colour.copyWith(shadowsWarmth: v.round())),
        ),
        _colourSlider(
          label: 'Green–Magenta',
          value: _clrShadowsTint,
          min: PhotoColourSettings.doseMin.toDouble(),
          max: PhotoColourSettings.doseMax.toDouble(),
          divisions: 200,
          onChanged: (v) => setState(() => _clrShadowsTint = v),
          onChangeEnd: (v) =>
              _commitColour(colour.copyWith(shadowsTint: v.round())),
        ),
        // Middle parts: the midtones range's two axes.
        const SizedBox(height: 6),
        const Text(
          'Middle parts',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        _colourSlider(
          label: 'Warm–Cool',
          value: _clrMidtonesWarmth,
          min: PhotoColourSettings.doseMin.toDouble(),
          max: PhotoColourSettings.doseMax.toDouble(),
          divisions: 200,
          onChanged: (v) => setState(() => _clrMidtonesWarmth = v),
          onChangeEnd: (v) => _commitColour(
              colour.copyWith(midtonesWarmth: v.round())),
        ),
        _colourSlider(
          label: 'Green–Magenta',
          value: _clrMidtonesTint,
          min: PhotoColourSettings.doseMin.toDouble(),
          max: PhotoColourSettings.doseMax.toDouble(),
          divisions: 200,
          onChanged: (v) => setState(() => _clrMidtonesTint = v),
          onChangeEnd: (v) =>
              _commitColour(colour.copyWith(midtonesTint: v.round())),
        ),
        // Bright parts: the highlights range's two axes.
        const SizedBox(height: 6),
        const Text(
          'Bright parts',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        _colourSlider(
          label: 'Warm–Cool',
          value: _clrHighlightsWarmth,
          min: PhotoColourSettings.doseMin.toDouble(),
          max: PhotoColourSettings.doseMax.toDouble(),
          divisions: 200,
          onChanged: (v) => setState(() => _clrHighlightsWarmth = v),
          onChangeEnd: (v) => _commitColour(
              colour.copyWith(highlightsWarmth: v.round())),
        ),
        _colourSlider(
          label: 'Green–Magenta',
          value: _clrHighlightsTint,
          min: PhotoColourSettings.doseMin.toDouble(),
          max: PhotoColourSettings.doseMax.toDouble(),
          divisions: 200,
          onChanged: (v) => setState(() => _clrHighlightsTint = v),
          onChangeEnd: (v) => _commitColour(
              colour.copyWith(highlightsTint: v.round())),
        ),
        // The finishing amounts: grain over the finished
        // picture, then the corners' darkening.
        const SizedBox(height: 10),
        _colourSlider(
          label: 'Grain',
          value: _clrGrain,
          min: PhotoColourSettings.amountMin.toDouble(),
          max: PhotoColourSettings.amountMax.toDouble(),
          divisions: 100,
          onChanged: (v) => setState(() => _clrGrain = v),
          onChangeEnd: (v) =>
              _commitColour(colour.copyWith(grain: v.round())),
        ),
        _colourSlider(
          label: 'Vignette',
          value: _clrVignette,
          min: PhotoColourSettings.amountMin.toDouble(),
          max: PhotoColourSettings.amountMax.toDouble(),
          divisions: 100,
          onChanged: (v) => setState(() => _clrVignette = v),
          onChangeEnd: (v) =>
              _commitColour(colour.copyWith(vignette: v.round())),
        ),
        // Reset colour: the whole shelf back to its defaults in
        // one commit — shown only while the shelf is off them
        // (at defaults there is nothing to reset).
        if (!colour.isDefault)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () {
                // The stored shelf resets, and the local drag
                // values follow it.
                _commitColour(const PhotoColourSettings());
                _syncColourLocals(_edit.colour);
              },
              child: const Text('Reset colour'),
            ),
          ),
      ],
    );
  }

  // The Filters panel's Double Exposure section, LAST in the
  // panel — the chain order law again: its blend is spliced onto
  // the finished picture, after the look and the deep-colour
  // shelf, so the section sits after both. With no second photo
  // it is one pick button; with one, the photo's name, the
  // blend-mode chips, the strength slider and a Remove button.
  Widget _buildDoubleExposureSection() {
    // The choice currently stored on the edit (the slider reads
    // the local drag value; the commits build from this).
    final exposure = _edit.doubleExposure;
    // The chosen photo's path (null = none chosen yet).
    final secondPath = exposure.secondPath;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Air between the Colour section and this one.
        const SizedBox(height: 14),
        // The section's title, in the Fix section's style.
        const Text(
          'Double Exposure',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        // What the section is, in one plain line.
        const Text('Blends a second photo over this one.'),
        const SizedBox(height: 8),
        if (secondPath == null)
          // No second photo yet: the one pick button.
          FilledButton.tonalIcon(
            // A key so tests can press the very button.
            key: const ValueKey<String>('photo-double-exposure-add'),
            onPressed: _pickSecondPhoto,
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: const Text('Add second photo'),
          )
        else ...[
          // The chosen photo's name (its path stays invisible —
          // the app never shows raw paths).
          Text(
            secondPath.split('/').last,
            style: TextStyle(
              color: Theme.of(context)
                  .colorScheme
                  .onSurface
                  .withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 8),
          // The blend modes as chips: six modes cannot share one
          // segmented row on a narrow phone, so they wrap.
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final mode in PhotoBlendMode.values)
                ChoiceChip(
                  label: Text(mode.label),
                  selected: exposure.blendMode == mode,
                  onSelected: (_) => _commit(_edit.copyWith(
                    doubleExposure: exposure.copyWith(blendMode: mode),
                  )),
                ),
            ],
          ),
          // The strength slider: free while dragging, committed
          // when the finger lifts (the panel's habit).
          _filterSlider(
            label: 'Strength',
            value: _dxOpacity,
            min: DoubleExposureSettings.opacityMin.toDouble(),
            max: DoubleExposureSettings.opacityMax.toDouble(),
            divisions: 100,
            format: (v) => '${v.round()}%',
            onChanged: (v) => setState(() => _dxOpacity = v),
            onChangeEnd: (v) => _commit(_edit.copyWith(
              doubleExposure: exposure.copyWith(opacity: v.round()),
            )),
          ),
          // Remove: the second photo goes; the mode and strength
          // stay remembered for the next one (the Background
          // choice's swatch habit).
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              // A key so tests can press the very button.
              key: const ValueKey<String>(
                  'photo-double-exposure-remove'),
              onPressed: () => _commit(_edit.copyWith(
                doubleExposure: exposure.copyWith(clearSecond: true),
              )),
              child: const Text('Remove second photo'),
            ),
          ),
        ],
      ],
    );
  }

  // The Double Exposure section's "Add second photo" flow: pick
  // one picture and store it as the edit's second photo. The pick
  // goes through the screen's picker seam (see
  // PhotoEditorScreen.secondPhotoPicker). The file is only
  // remembered (its path) — the export reads it later; the mode
  // and strength keep whatever they were, so replacing the photo
  // inherits them.
  Future<void> _pickSecondPhoto() async {
    // The pick (null when the user cancelled).
    final path =
        await (widget.secondPhotoPicker?.call() ?? _pickSecondFromFiles());
    // Cancelled (or the screen is gone): nothing to do.
    if (path == null || !mounted) return;
    // Store the photo on the edit — an ordinary commit, so the
    // remembered save and the preview follow it.
    _commit(_edit.copyWith(
      doubleExposure: _edit.doubleExposure.copyWith(secondPath: path),
    ));
  }

  // The platform route behind the second-photo picker seam: the
  // system file picker in image mode (the Change photo flow's own
  // pick).
  Future<String?> _pickSecondFromFiles() async {
    // file_picker with the image type.
    final files = await FilePicker.pickFiles(type: FileType.image);
    // The user cancelled the picker: nothing to do.
    if (files.isEmpty) return null;
    // The one chosen file (single pick — one second photo).
    final file = files.first;
    // Path of the picked file (null on platforms that stream bytes).
    final path = file.path;
    if (path == null) {
      // No usable file came back: say so plainly instead of
      // storing a photo the export could never read.
      if (!mounted) return null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not use ${file.name} as a second photo'),
        ),
      );
      return null;
    }
    return path;
  }

  // The Filters panel's "My Looks" section: the SAME shelf the
  // video editor shows (same store, same tiles, same save
  // button) — the photo's FilterSettings is the same model, so a
  // look saved here applies there and the other way round. A look
  // is a RECIPE: tapping a tile sets the whole FilterSettings in
  // one undo step, and the sliders below stay live afterwards.
  // The shelf's cap is printed under the button, and a gone-LUT
  // apply is named in the message line under the tiles.
  Widget _buildMyLooksSection({
    required FilterSettings look,
    required Color accent,
  }) {
    // Whether the current grade is worth saving at all: a fully
    // neutral grade (no preset, no LUT, no Character, no
    // adjustments) has no filter chain — saving it would store a
    // look that does nothing.
    final canSave = look.ffmpegChain != null;
    // The photo's filter as stored text, for marking the tile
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
                _PhotoMyLookTile(
                  key: ValueKey<String>('my-look-$i'),
                  look: _myLooks[i],
                  edit: _edit,
                  previews: _previews,
                  isSelected: jsonEncode(_myLooks[i].filter.toJson()) ==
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

  // One filter adjustment row: the name, the slider, and the live
  // value — the video Filters panel's shared row, unchanged.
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
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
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

  // The Text panel: the photo's one title — the words, position,
  // size, colour and style, in the video Text panel's shape. (No
  // timing row: a still photo has no duration for a title to last.)
  Widget _buildTextPanel() {
    // The title currently stored on the edit.
    final title = _edit.title;
    // The capped height, the same maths as the Filters panel.
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('photo-text-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Text'),
            // Styles: the whole-recipe tiles, exactly as in the
            // video Text panel — one tap sets the style, colour,
            // size, spacing and capitals together. A photo has
            // no arrival, so the recipe's animation is NOT
            // applied (the edit's own animation value is kept —
            // it means nothing on a still, and dropping it would
            // rewrite a field this panel never shows).
            const Text(
              'Styles',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            _PhotoTitleStylePresetTiles(
              renderer: _pngRenderer,
              onSelected: (preset) => _commit(
                _edit.copyWith(
                  title: preset
                      .applyTo(_edit.title)
                      .copyWith(animation: _edit.title.animation),
                ),
                baseChanged: false,
              ),
            ),
            const SizedBox(height: 4),
            // The one recipe part a photo skips, said out loud.
            const Text(
              'A photo has no title animation, so that part of '
              'a style is skipped here.',
              style: TextStyle(fontSize: 12, color: Colors.white60),
            ),
            const SizedBox(height: 10),
            // Effects: the whole-image transformations laid over
            // the drawn title, exactly as in the video Text
            // panel — one tile per effect, the chosen one
            // marked, one commit per tap. A photo's title DOES
            // carry its effect (a still has no arrival, but the
            // finished drawing is the same drawing).
            const Text(
              'Effects',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            _PhotoTitleEffectTiles(
              renderer: _pngRenderer,
              selected: title.effect,
              // A bent title draws no effect (the arc is painted
              // letter by letter; effects are whole-image), so
              // the tiles sleep while a bend is on — and the
              // line under them says why, in print.
              enabled: title.bend == 0,
              onSelected: (effect) => _commit(
                _edit.copyWith(
                  title: _edit.title.copyWith(effect: effect),
                ),
                baseChanged: false,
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
            // The words themselves. Every change lands in the edit
            // at once, so the panel and the photo never disagree.
            TextField(
              controller: _titleController,
              decoration: const InputDecoration(
                hintText: 'Title text',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (value) => _commit(
                _edit.copyWith(
                  title: _edit.title.copyWith(text: value),
                ),
                baseChanged: false,
              ),
            ),
            const SizedBox(height: 6),
            // Position: where the title sits on the photo.
            SegmentedButton<TitlePosition>(
              segments: const [
                ButtonSegment(value: TitlePosition.top, label: Text('Top')),
                ButtonSegment(
                    value: TitlePosition.center, label: Text('Center')),
                ButtonSegment(
                    value: TitlePosition.bottom, label: Text('Bottom')),
              ],
              selected: {title.position},
              onSelectionChanged: (s) => _commit(
                _edit.copyWith(
                  title: _edit.title.copyWith(position: s.first),
                ),
                baseChanged: false,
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
              onSelectionChanged: (s) => _commit(
                _edit.copyWith(title: _edit.title.copyWith(size: s.first)),
                baseChanged: false,
              ),
            ),
            const SizedBox(height: 6),
            // My Brand colours, FIRST in the colour row (the
            // kit surfaces where it is used): one chip per saved
            // colour, its name under it; a tap paints the title
            // with that colour — the custom colour on the title
            // settings, over the built-in choice underneath.
            if (_brandKit.colours.isNotEmpty) ...[
              BrandColourChips(
                colours: _brandKit.colours,
                selectedArgb: title.customArgb,
                onPick: (brand) => _commit(
                  _edit.copyWith(
                    title: _edit.title.copyWith(customArgb: brand.argb),
                  ),
                  baseChanged: false,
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
              onSelectionChanged: (s) => _commit(
                // A built-in pick clears any brand colour: the
                // row the user just tapped is the colour the
                // title gets.
                _edit.copyWith(
                  title: _edit.title.copyWith(
                    color: s.first,
                    clearCustomArgb: true,
                  ),
                ),
                baseChanged: false,
              ),
            ),
            // "Save this colour to My Brand" — the kit grows
            // from the work, exactly as in the video Text panel:
            // shown while the title wears a BUILT-IN colour.
            if (title.customArgb == null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  // A key so tests can address the action.
                  key: const ValueKey<String>(
                    'photo-save-colour-to-brand',
                  ),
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
            // chips rendered by the title PNG renderer, exactly
            // like the video Text panel's.
            _PhotoTitleStylePreviews(
              renderer: _pngRenderer,
              sampleText:
                  title.text.trim().isEmpty ? 'Title' : title.text,
              color: title.color,
              customArgb: title.customArgb,
              selected: title.style,
              onSelected: (style) => _commit(
                _edit.copyWith(
                  title: _edit.title.copyWith(style: style),
                ),
                baseChanged: false,
              ),
            ),
            const SizedBox(height: 8),
            // Bend: the title's line of letters curves — up like
            // a rainbow or down like a smile — the same field and
            // slider as the video Text panel's. (No typewriter
            // caveat here: a photo's title never types.)
            Row(
              children: [
                // The control's name, the panel's slider width.
                const SizedBox(width: 92, child: Text('Bend')),
                // The slider itself, taking the middle of the row.
                Expanded(
                  child: Slider(
                    // A key so tests can address the slider.
                    key: const ValueKey<String>('photo-title-bend'),
                    value: title.bend.toDouble(),
                    min: TitleSettings.bendMin.toDouble(),
                    max: TitleSettings.bendMax.toDouble(),
                    divisions: 40,
                    onChanged: (v) => _commit(
                      _edit.copyWith(
                        title: _edit.title.copyWith(bend: v.round()),
                      ),
                      baseChanged: false,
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
            // The slider's ends in plain words, as in the video
            // panel: down, flat, up.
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
            // Clear: empty words and default choices — no title.
            // Greyed out when the title is already the default.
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
                        title.letterSpacing == 0 &&
                        !title.allCaps &&
                        title.bend == 0 &&
                        title.animation == TitleAnimation.none
                    ? null
                    : () {
                        // Empty the field as well as the edit.
                        _titleController.clear();
                        _commit(
                          _edit.copyWith(title: const TitleSettings()),
                          baseChanged: false,
                        );
                      },
                child: const Text('Clear'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // The Sticker panel: the photo's ONE sticker — the emoji grid,
  // the graphic Badges and the My stickers shelf (the user's own
  // photos, wave 39), then position and size, in the video
  // Sticker panel's shape. (No timing row: a still has no duration.)
  Widget _buildStickerPanel() {
    // The sticker currently stored on the edit.
    final sticker = _edit.sticker;
    // The theme accent, used to mark the chosen cell.
    final accent = Theme.of(context).colorScheme.primary;
    // The capped height, the same maths as the other panels.
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly.
        key: const ValueKey<String>('photo-sticker-panel-scroll'),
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
            // row. Choosing one replaces any badge (one sticker).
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
                // True when this emoji is the photo's sticker
                // (no badge and no photo chosen — one sticker).
                final isSelected = sticker.badge == null &&
                    sticker.imagePath.isEmpty &&
                    sticker.emoji == emoji;
                return InkWell(
                  onTap: () => _commit(
                    _edit.copyWith(
                      sticker: sticker.copyWith(
                        emoji: emoji,
                        clearBadge: true,
                        clearImage: true,
                      ),
                    ),
                    baseChanged: false,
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
            // The badge grid: one pill per badge, drawn in the
            // badge's own colour — a faithful preview of the PNG
            // the save will draw.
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
                // True when this badge is the photo's sticker.
                final isSelected = sticker.badge == badge;
                return InkWell(
                  onTap: () => _commit(
                    _edit.copyWith(
                      sticker: sticker.copyWith(
                        emoji: '',
                        badge: badge,
                        clearImage: true,
                      ),
                    ),
                    baseChanged: false,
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
            // (wave 39) — the video Sticker panel's shelf, the
            // same store, so the two editors share one shelf.
            const Text(
              'My stickers',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            // The shelf's thumbnails, newest first: a tap
            // chooses that photo as the photo's sticker (one
            // commit), its ✕ (or a long-press) removes the copy
            // from the shelf. The chosen one carries the accent
            // outline, like every other group here.
            if (_myStickers.isNotEmpty) ...[
              Wrap(
                // A key so tests can address the shelf directly.
                key: const ValueKey<String>('photo-my-stickers-shelf'),
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final path in _myStickers)
                    MyStickerTile(
                      path: path,
                      selected: sticker.imagePath == path,
                      accent: accent,
                      onChoose: () => _commit(
                        _edit.copyWith(
                          sticker: sticker.copyWith(
                            emoji: '',
                            clearBadge: true,
                            imagePath: path,
                          ),
                        ),
                        baseChanged: false,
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
              key: const ValueKey<String>('photo-my-sticker-add'),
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
            // Position: where the sticker sits on the photo.
            SegmentedButton<TitlePosition>(
              segments: const [
                ButtonSegment(value: TitlePosition.top, label: Text('Top')),
                ButtonSegment(
                    value: TitlePosition.center, label: Text('Center')),
                ButtonSegment(
                    value: TitlePosition.bottom, label: Text('Bottom')),
              ],
              selected: {sticker.position},
              onSelectionChanged: (s) => _commit(
                _edit.copyWith(
                  sticker: _edit.sticker.copyWith(position: s.first),
                ),
                baseChanged: false,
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
              onSelectionChanged: (s) => _commit(
                _edit.copyWith(
                  sticker: _edit.sticker.copyWith(size: s.first),
                ),
                baseChanged: false,
              ),
            ),
            // Remove: back to no sticker at all. Greyed out when
            // there is no sticker.
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: sticker.hasSticker
                    ? () => _commit(
                          _edit.copyWith(
                            sticker: const StickerSettings(),
                          ),
                          baseChanged: false,
                        )
                    : null,
                child: const Text('Remove sticker'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // The Size panel: the canvas shape choices, labelled plainly,
  // the Background row (what fills the leftover space on a fixed
  // shape — the video Size panel's choice, shared), one honest
  // line about what a shape does (which follows the Background
  // choice), plus the size the saved photo will be.
  Widget _buildSizePanel() {
    // The finished photo's size, when it can be known.
    final out = photoOutputSize(_edit);
    // The capped height, the same maths as the other panels: on
    // a short screen this panel scrolls inside its cap instead of
    // pushing the screen's fixed column over its height.
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly
        // (its sibling panels all carry one).
        key: const ValueKey<String>('photo-size-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Size'),
            // The five shapes, labelled the way beginners say
            // them. The compact style (smaller labels, tighter
            // padding) is what lets FIVE segments share a narrow
            // phone's width — the video panel's four fit plainly,
            // five do not (a 320-wide screen overflowed by a
            // pixel at the default size).
            SegmentedButton<PhotoCanvas>(
              style: const ButtonStyle(
                textStyle: WidgetStatePropertyAll(
                  TextStyle(fontSize: 12),
                ),
                visualDensity: VisualDensity.compact,
              ),
              // No tick on the chosen segment: with five segments
              // the tick's reserved space is what pushed the row a
              // pixel past a narrow screen's width — the filled
              // background already shows which shape is chosen.
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                    value: PhotoCanvas.original, label: Text('Original')),
                ButtonSegment(
                    value: PhotoCanvas.square11, label: Text('1:1')),
                ButtonSegment(
                    value: PhotoCanvas.portrait45, label: Text('4:5')),
                ButtonSegment(
                    value: PhotoCanvas.portrait916, label: Text('9:16')),
                ButtonSegment(
                    value: PhotoCanvas.landscape169, label: Text('16:9')),
              ],
              selected: {_edit.canvas},
              onSelectionChanged: (s) =>
                  _commit(_edit.copyWith(canvas: s.first)),
            ),
            // The Background row (the shared chooser), only on a
            // fixed shape: on "Original" the photo keeps its own
            // shape and there is no leftover space to fill, so the
            // choice would do nothing — and a control that does
            // nothing reads as a bug.
            if (_edit.canvas != PhotoCanvas.original) ...[
              const SizedBox(height: 10),
              BackgroundRow(
                background: _edit.background,
                onChanged: (background) =>
                    _commit(_edit.copyWith(background: background)),
                // The My Brand colours join the swatches when
                // the kit holds any.
                brandColours: _brandKit.colours,
              ),
            ],
            const SizedBox(height: 8),
            // What a shape does, in plain words — the words follow
            // the Background choice: the black default crops the
            // photo in the middle to fill the shape; Blur/Colour
            // instead keep the photo whole and fill the leftover
            // space. "Original" keeps the photo's own shape.
            Text(
              switch (_edit.background.fill) {
                BackgroundFill.black =>
                  'The photo is cropped in the middle to fit the shape. '
                      '“Original” keeps the photo’s own shape.',
                BackgroundFill.blur =>
                  'The photo stays whole in the shape; the empty space '
                      'is filled with a blurred copy of it. “Original” '
                      'keeps the photo’s own shape.',
                BackgroundFill.colour =>
                  'The photo stays whole in the shape; the empty space '
                      'is filled with this colour. “Original” keeps the '
                      'photo’s own shape.',
              },
            ),
            const SizedBox(height: 10),
            // The save format: JPG (the standing default) or PNG
            // (lossless, bigger). The compact style matches the
            // canvas row above. Shown whatever the shape — the
            // format is a property of the save, not of the shape.
            SegmentedButton<PhotoSaveFormat>(
              // A key so tests can address the choice directly.
              key: const ValueKey<String>('photo-save-format'),
              style: const ButtonStyle(
                textStyle: WidgetStatePropertyAll(
                  TextStyle(fontSize: 12),
                ),
                visualDensity: VisualDensity.compact,
              ),
              // No tick on the chosen segment, like the canvas row.
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                    value: PhotoSaveFormat.jpg, label: Text('JPG')),
                ButtonSegment(
                    value: PhotoSaveFormat.png, label: Text('PNG')),
              ],
              selected: {_edit.saveFormat},
              onSelectionChanged: (s) =>
                  _commit(_edit.copyWith(saveFormat: s.first)),
            ),
            // The saved size and format, when the photo's size
            // is known.
            if (out.width > 0 && out.height > 0) ...[
              const SizedBox(height: 4),
              Text(
                'Saved photo: ${out.width} × ${out.height} '
                '· ${_edit.saveFormat.label}',
                style: TextStyle(
                  color: Theme.of(context)
                      .colorScheme
                      .onSurface
                      .withValues(alpha: 0.7),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // The Turn panel: quarter turns left and right, and the
  // sideways flip — small, real controls, with one plain line
  // saying how the photo currently stands.
  Widget _buildTurnPanel() {
    // How the photo stands, in plain words.
    final turned = switch (_edit.quarterTurns % 4) {
      0 => 'the way it was taken',
      1 => 'turned 90° right',
      2 => 'upside down',
      _ => 'turned 90° left',
    };
    // The capped height, the same maths as the other panels: on
    // a short screen this panel scrolls inside its cap instead of
    // pushing the screen's fixed column over its height.
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Turn'),
        // The three controls, side by side, big enough to tap.
        Row(
          children: [
            // Turn left: one quarter turn counter-clockwise.
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: () => _commit(_edit.copyWith(
                  quarterTurns: (_edit.quarterTurns + 3) % 4,
                )),
                icon: const Icon(Icons.rotate_left),
                label: const Text('Left'),
              ),
            ),
            const SizedBox(width: 8),
            // Turn right: one quarter turn clockwise.
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: () => _commit(_edit.copyWith(
                  quarterTurns: (_edit.quarterTurns + 1) % 4,
                )),
                icon: const Icon(Icons.rotate_right),
                label: const Text('Right'),
              ),
            ),
            const SizedBox(width: 8),
            // Flip: mirror the photo sideways (again = back).
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: () =>
                    _commit(_edit.copyWith(flipH: !_edit.flipH)),
                icon: const Icon(Icons.flip),
                label: const Text('Flip'),
              ),
            ),
              ],
            ),
            const SizedBox(height: 8),
            // The current state, in plain words.
            Text(
              'The photo is $turned${_edit.flipH ? ', flipped sideways' : ''}.',
            ),
            const SizedBox(height: 10),
            // Straighten: the fine rotation that levels a tilted
            // photo — the shared slider row, in whole degrees.
            // The drag moves freely; the angle lands in the edit
            // when the finger lifts (one change per drag, like
            // every slider in this app).
            _filterSlider(
              label: 'Straighten',
              value: _turnStraighten,
              min: PhotoEdit.straightenMin.toDouble(),
              max: PhotoEdit.straightenMax.toDouble(),
              divisions:
                  PhotoEdit.straightenMax - PhotoEdit.straightenMin,
              format: (v) => '${v.round()}°',
              onChanged: (v) => setState(() => _turnStraighten = v),
              onChangeEnd: (v) =>
                  _commit(_edit.copyWith(straighten: v.round())),
            ),
            // What straightening does to the edges, in plain
            // words: the turned picture is cropped to fit, so
            // the corners of the tilt are cut away, never padded.
            const Text(
              'Levels a tilted photo. The picture is cropped a '
              'little to fit, so no empty corners show.',
            ),
          ],
        ),
      ),
    );
  }

  // The Frame panel (wave 62): a border around the finished
  // photo — a thickness (None / Thin / Medium / Thick) and a
  // colour (the Text panel's colour-row habit: one segmented
  // row). The border wraps the WHOLE finished picture — the
  // words and the sticker sit inside it — and its thickness is
  // a share of the photo's smaller side, so it reads the same
  // on any photo. The colour row stands only while a border
  // stands: with no thickness chosen a colour would do
  // nothing, and a control that does nothing reads as a bug
  // (the Size panel's Background-row rule). The picked colour
  // is remembered while the border is off, like every swatch
  // in this app.
  Widget _buildFramePanel() {
    // The frame as it stands.
    final frame = _edit.frame;
    // The capped height, the same maths as the other panels.
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        // A key so tests can address this scroll view directly
        // (its sibling panels all carry one).
        key: const ValueKey<String>('photo-frame-panel-scroll'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Frame'),
            // The four thicknesses, labelled the way beginners
            // say them. The compact style matches the Size
            // panel's rows.
            SegmentedButton<PhotoFrameThickness>(
              // A key so tests can address the choice directly.
              key: const ValueKey<String>('photo-frame-thickness'),
              style: const ButtonStyle(
                textStyle: WidgetStatePropertyAll(
                  // The family is named (design_widgets' habit):
                  // a bare size here would drop the theme's
                  // Inter from the labels.
                  TextStyle(fontSize: 12, fontFamily: 'Inter'),
                ),
                visualDensity: VisualDensity.compact,
              ),
              // No tick on the chosen segment, like the Size
              // panel's rows — the filled background shows it.
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                    value: PhotoFrameThickness.none, label: Text('None')),
                ButtonSegment(
                    value: PhotoFrameThickness.thin, label: Text('Thin')),
                ButtonSegment(
                    value: PhotoFrameThickness.medium,
                    label: Text('Medium')),
                ButtonSegment(
                    value: PhotoFrameThickness.thick, label: Text('Thick')),
              ],
              selected: {frame.thickness},
              onSelectionChanged: (s) => _commit(_edit.copyWith(
                frame: frame.copyWith(thickness: s.first),
              )),
            ),
            // The colour row, only while a border stands (see
            // the header): the frame's four colours, the Text
            // panel's colour row in the same compact style.
            if (frame.isActive) ...[
              const SizedBox(height: 10),
              SegmentedButton<PhotoFrameColour>(
                // A key so tests can address the choice directly.
                key: const ValueKey<String>('photo-frame-colour'),
                style: const ButtonStyle(
                  textStyle: WidgetStatePropertyAll(
                    // The family named, like the row above.
                    TextStyle(fontSize: 12, fontFamily: 'Inter'),
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                // No tick on the chosen segment, like the rows
                // above.
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                      value: PhotoFrameColour.white, label: Text('White')),
                  ButtonSegment(
                      value: PhotoFrameColour.black, label: Text('Black')),
                  ButtonSegment(
                      value: PhotoFrameColour.orange,
                      label: Text('Orange')),
                  ButtonSegment(
                      value: PhotoFrameColour.yellow,
                      label: Text('Yellow')),
                ],
                selected: {frame.colour},
                onSelectionChanged: (s) => _commit(_edit.copyWith(
                  frame: frame.copyWith(colour: s.first),
                )),
              ),
            ],
            const SizedBox(height: 8),
            // What the border does, in plain words.
            const Text(
              'A border around the finished photo — your words '
              'and sticker sit inside it. Its thickness is a '
              'share of the photo’s smaller side, so it looks '
              'the same on any photo.',
            ),
          ],
        ),
      ),
    );
  }

  // The Save panel: while the render runs, a spinner line; after
  // it, the plain-words result box and the Share photo button —
  // the video Export panel's shape, for photos.
  Widget _buildSavePanel() {
    // The capped height, the same maths as the other panels.
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Save', closable: false),
            // While the render runs: a bar + the word.
            if (_saving) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 4),
              const Text('Saving…'),
            ],
            // The result message, when there is one.
            if (_saveMessage.isNotEmpty) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _saveFailed
                      ? Colors.red.withValues(alpha: 0.15)
                      : Colors.green.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(_saveMessage),
              ),
            ],
            // After a save produced a photo (whether the Gallery
            // save worked or not): send it straight out.
            if (_lastSavedPath != null && !_saving) ...[
              const SizedBox(height: 12),
              SizedBox(
                height: 56,
                child: ElevatedButton.icon(
                  onPressed: _shareSaved,
                  icon: const Icon(Icons.share, size: 28),
                  label: const Text(
                    'Share photo',
                    style: TextStyle(fontSize: 20),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // The Batch panel (wave 42): while the batch runs, a bar,
  // the spoken position ("Photo 2 of 5…") and the Cancel
  // button; after it, the tally in the Save panel's result box
  // (red when a photo could not be done) and a Done button that
  // puts the panel away. The Save panel's shape, for many
  // photos.
  Widget _buildBatchPanel() {
    // The capped height, the same maths as the other panels.
    final maxPanelHeight = MediaQuery.sizeOf(context).height - 312;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: maxPanelHeight < 200 ? 200 : maxPanelHeight,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _panelHeader('Many photos', closable: false),
            // While the batch runs: a bar, the position, Cancel.
            if (_batching) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 4),
              // The position line, exactly as the runner speaks
              // it ("Photo 2 of 5…").
              Text(
                _batchProgress,
                key: const ValueKey<String>('batch-progress'),
              ),
              const SizedBox(height: 12),
              // Cancel: raises the flag the runner reads between
              // photos — the photo already rendering finishes
              // and is saved; the rest never start. Once raised,
              // the button sleeps and the stopping line speaks.
              if (!_batchCancelRequested)
                OutlinedButton(
                  key: const ValueKey<String>('batch-cancel'),
                  onPressed: () =>
                      setState(() => _batchCancelRequested = true),
                  child: const Text('Cancel'),
                )
              else
                const Text('Stopping after this photo…'),
            ],
            // The tally, when the run has spoken.
            if (!_batching && _batchMessage.isNotEmpty) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _batchFailed
                      ? Colors.red.withValues(alpha: 0.15)
                      : Colors.green.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: SelectableText(
                  _batchMessage,
                  key: const ValueKey<String>('batch-summary'),
                ),
              ),
              const SizedBox(height: 12),
              // Done: put the panel away (the Edit file row
              // returns) — the batch itself is already finished.
              SizedBox(
                height: 48,
                child: ElevatedButton(
                  key: const ValueKey<String>('batch-done'),
                  onPressed: () => setState(() => _batchMessage = ''),
                  child: const Text(
                    'Done',
                    style: TextStyle(fontSize: 18),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // The tool line: ONE horizontal row of big icon+label buttons,
  // fixed at the bottom — the video editor's tool line, with the
  // photo tools.
  Widget _buildToolLine() {
    // Busy (saving, or a batch rendering) disables the tools.
    final busy = _saving || _batching;
    return SafeArea(
      top: false,
      child: Container(
        // A top divider sets the tool line apart from the panels.
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Colors.white12)),
        ),
        height: 84,
        child: ListView(
          // A key so tests can address this row directly.
          key: const ValueKey<String>('photo-tool-line'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          children: [
            // Filters: the colour look (presets + sliders).
            _toolButton(
              icon: const Icon(Icons.tune, size: 26),
              label: 'Filters',
              selected: _openTool == _PhotoTool.filters,
              onPressed: busy ? null : () => _toggleTool(_PhotoTool.filters),
            ),
            // Text: the title editor (words + look).
            _toolButton(
              icon: const Icon(Icons.text_fields, size: 26),
              label: 'Text',
              selected: _openTool == _PhotoTool.text,
              onPressed: busy ? null : () => _toggleTool(_PhotoTool.text),
            ),
            // Sticker: the emoji + badge grids.
            _toolButton(
              icon: const Icon(Icons.emoji_emotions_outlined, size: 26),
              label: 'Sticker',
              selected: _openTool == _PhotoTool.sticker,
              onPressed: busy ? null : () => _toggleTool(_PhotoTool.sticker),
            ),
            // Size: the canvas shape choices.
            _toolButton(
              icon: const Icon(Icons.aspect_ratio, size: 26),
              label: 'Size',
              selected: _openTool == _PhotoTool.size,
              onPressed: busy ? null : () => _toggleTool(_PhotoTool.size),
            ),
            // Turn: quarter turns + the sideways flip.
            _toolButton(
              icon: const Icon(Icons.rotate_right, size: 26),
              label: 'Turn',
              selected: _openTool == _PhotoTool.turn,
              onPressed: busy ? null : () => _toggleTool(_PhotoTool.turn),
            ),
            // Frame: a border around the finished photo
            // (wave 62).
            _toolButton(
              icon: const Icon(Icons.border_outer, size: 26),
              label: 'Frame',
              selected: _openTool == _PhotoTool.frame,
              onPressed: busy ? null : () => _toggleTool(_PhotoTool.frame),
            ),
            // Edits: the applied steps as a list — an eye to
            // rest each one, a ✕ to take it off (wave 47).
            _toolButton(
              icon: const Icon(Icons.list_alt, size: 26),
              label: 'Edits',
              selected: _openTool == _PhotoTool.edits,
              onPressed: busy ? null : () => _toggleTool(_PhotoTool.edits),
            ),
          ],
        ),
      ),
    );
  }

  // One tool-line button: a big icon over a short label, in a
  // fixed width so the row reads evenly — the video editor's tool
  // button's twin (the open tool is marked by accent tint alone
  // since wave 28 — no pill behind the icon).
  Widget _toolButton({
    required Widget icon,
    required String label,
    required VoidCallback? onPressed,
    bool selected = false,
  }) {
    // The theme accent, used to mark the open tool.
    final accent = Theme.of(context).colorScheme.primary;
    // Foreground for this button: accent when its panel is open,
    // dimmed when disabled, plain otherwise.
    final Color fg = selected
        ? accent
        : (onPressed == null ? Colors.white38 : Colors.white);
    return SizedBox(
      width: 76,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: fg,
          padding: const EdgeInsets.symmetric(vertical: 4),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // The tool's icon. The padded box stays so the row's
            // rhythm never changes, but it paints nothing — the
            // open tool reads from its accent tint alone.
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: IconTheme(data: IconThemeData(color: fg), child: icon),
            ),
            const SizedBox(height: 4),
            // The tool's name — always visible, never icon-only.
            Text(
              label,
              style: TextStyle(fontSize: 11, color: fg),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

// One Filters-panel preset tile for the photo editor: this photo
// with the tile's preset applied (rendered by the photo preview
// service), the preset's name on a bar at the tile's bottom, and
// an accent outline on the applied one — the video Filters tile's
// presentation, unchanged. The None tile is the plain dark tile
// with the no-entry mark and never asks for a render.
class _PhotoFilterTile extends StatefulWidget {
  const _PhotoFilterTile({
    required this.preset,
    required this.edit,
    required this.previews,
    required this.isSelected,
    required this.accent,
    required this.onTap,
  });

  // The preset this tile stands for.
  final VideoFilterPreset preset;

  // The photo edit whose picture the preview grades (the tile
  // renders it with THIS tile's preset laid over its look).
  final PhotoEdit edit;

  // The preview renderer (the screen's shared service).
  final PhotoPreviewService previews;

  // True when this preset is the edit's applied grade.
  final bool isSelected;

  // The theme accent, for the selection outline.
  final Color accent;

  // Tapping the tile applies (or, for None, clears) the preset.
  final VoidCallback onTap;

  @override
  State<_PhotoFilterTile> createState() => _PhotoFilterTileState();
}

class _PhotoFilterTileState extends State<_PhotoFilterTile> {
  // The rendered preview picture. Null = not loaded yet, or no
  // preview could be made — the tile shows its name-only look.
  File? _preview;

  // The edit identity the current load belongs to, so a late
  // answer for an old state never overwrites a newer tile.
  String _loadKey = '';

  // The identity of one load: everything about the edit that
  // changes the tile's picture (the photo, its shape and turns,
  // the background fill — the tile's preview edit inherits it, so
  // a fill change re-renders the tile — and this tile's preset).
  String _keyFor(PhotoEdit edit) =>
      '${edit.sourcePath}|${edit.canvas.name}|${edit.quarterTurns}|'
      '${edit.flipH}|${edit.background.fill.name}|'
      '${edit.background.colour.name}|${widget.preset.name}';

  @override
  void initState() {
    super.initState();
    // Start pulling this tile's preview right away.
    _load();
  }

  @override
  void didUpdateWidget(_PhotoFilterTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A different photo (or the same photo re-shaped/re-turned):
    // the picture on show belongs to the old state — load the new.
    if (_keyFor(widget.edit) != _loadKey) _load();
  }

  // Asks the service for this tile's preview: the photo graded
  // with THIS preset (at full strength, without the hand
  // adjustments — the tile sells the preset, like the video
  // tiles). The None tile never asks.
  void _load() {
    // Remember which state this load answers for.
    final key = _keyFor(widget.edit);
    _loadKey = key;
    // Back to "not loaded yet" while the new preview comes.
    _preview = null;
    // The None tile settles immediately (its look is the tile).
    if (widget.preset == VideoFilterPreset.none) return;
    // The tile's own preview edit: the photo as it stands, with
    // this preset as its whole look. The look's shut eyes are
    // cleared for the candidate (wave 47): an eye rests the
    // CURRENT look, and this tile previews a different one —
    // the photo's other standing work (fix, colour, shape)
    // still applies, as it always has.
    final tileEdit = widget.edit.copyWith(
      filter: FilterSettings(preset: widget.preset),
      disabledSteps: widget.edit.disabledSteps.difference(photoLookSteps),
    );
    widget.previews.previewFor(tileEdit).then((file) {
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
      borderRadius: BorderRadius.circular(10),
      child: Container(
        decoration: BoxDecoration(
          // The None tile is plain dark; the others sit on the
          // panel's neutral fill until their picture covers them.
          color: preset == VideoFilterPreset.none
              ? Colors.black38
              : Colors.white10,
          border: Border.all(
            color: widget.isSelected ? widget.accent : Colors.white24,
            width: widget.isSelected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: ClipRRect(
          // The picture and the name bar follow the tile's rounding.
          borderRadius: BorderRadius.circular(9),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // The graded photo itself, cropped to fill the tile.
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
              // The name bar: the preset's name on a dark strip at
              // the tile's bottom.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  color: Colors.black.withValues(alpha: 0.65),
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

// The photo Filters grid's LUT tile — the video grid's LUT tile
// mirrored: the grade slot's second source, sitting right after
// the preset tiles in the same visual family. While a LUT is
// loaded the tile shows this photo graded by the LUT itself (the
// photo preview service renders it — its cache key covers the
// whole filter, LUT path included), the LUT's name on the bottom
// bar, and the accent outline while the LUT is the edit's grade.
// While NO LUT is loaded the tile is the "Add LUT" invitation: an
// upload mark and its label. Tapping it (in either state) opens
// the .cube picker — a tap on the loaded tile therefore REPLACES
// the LUT; the None tile is how a LUT is removed.
class _PhotoLutTile extends StatefulWidget {
  const _PhotoLutTile({
    required this.edit,
    required this.previews,
    required this.lutName,
    required this.isSelected,
    required this.accent,
    required this.onTap,
  });

  // The photo edit whose picture the preview grades (the tile
  // renders it with the edit's loaded LUT as its whole look).
  final PhotoEdit edit;

  // The preview renderer (the screen's shared service).
  final PhotoPreviewService previews;

  // The loaded LUT's display name (null = no LUT loaded: the
  // tile shows its "Add LUT" face and asks for no preview).
  final String? lutName;

  // True when the LUT is the edit's applied grade.
  final bool isSelected;

  // The theme accent, for the selection outline.
  final Color accent;

  // Tapping the tile opens the .cube picker (load or replace).
  final VoidCallback onTap;

  @override
  State<_PhotoLutTile> createState() => _PhotoLutTileState();
}

class _PhotoLutTileState extends State<_PhotoLutTile> {
  // The rendered preview picture. Null = not loaded yet, or no
  // preview could be made — the tile shows its name-only look.
  File? _preview;

  // The edit identity the current load belongs to, so a late
  // answer for an old state never overwrites a newer tile.
  String _loadKey = '';

  // The identity of one load: everything about the edit that
  // changes the tile's picture, plus the LUT's stored path (a
  // replaced LUT is a different preview even at the same name).
  String _keyFor(PhotoEdit edit) =>
      '${edit.sourcePath}|${edit.canvas.name}|${edit.quarterTurns}|'
      '${edit.flipH}|${edit.background.fill.name}|'
      '${edit.background.colour.name}|lut:${edit.filter.lutPath ?? ''}';

  @override
  void initState() {
    super.initState();
    // Start pulling this tile's preview right away.
    _load();
  }

  @override
  void didUpdateWidget(_PhotoLutTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A different photo (or another LUT): the picture on show
    // belongs to the old state — load the new one.
    if (_keyFor(widget.edit) != _loadKey) _load();
  }

  // Asks the service for this tile's preview: the photo graded
  // with the loaded LUT alone (at full strength, without the hand
  // adjustments — the tile sells the LUT, like the preset tiles).
  // With no LUT loaded there is nothing to ask for.
  void _load() {
    // Remember which state this load answers for.
    final key = _keyFor(widget.edit);
    _loadKey = key;
    // Back to "not loaded yet" while the new preview comes.
    _preview = null;
    // The unloaded tile settles immediately (its look is the tile).
    final look = widget.edit.filter;
    if (!look.hasLut) return;
    // The tile's own preview edit: the photo as it stands, with
    // the LUT as its whole look. The look's shut eyes are
    // cleared for the candidate, like the preset tiles (wave
    // 47): the eye rests the current look, not this preview.
    final tileEdit = widget.edit.copyWith(
      filter: FilterSettings(lutPath: look.lutPath, lutName: look.lutName),
      disabledSteps: widget.edit.disabledSteps.difference(photoLookSteps),
    );
    widget.previews.previewFor(tileEdit).then((file) {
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
      borderRadius: BorderRadius.circular(10),
      child: Container(
        decoration: BoxDecoration(
          // The panel's neutral fill until (and unless) the graded
          // picture covers it — the preset tiles' habit.
          color: Colors.white10,
          border: Border.all(
            color: widget.isSelected ? widget.accent : Colors.white24,
            width: widget.isSelected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: ClipRRect(
          // The picture and the name bar follow the tile's rounding.
          borderRadius: BorderRadius.circular(9),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // The LUT-graded photo itself, cropped to fill.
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
              // The name bar: the LUT's name (or "Add LUT") on a
              // dark strip at the tile's bottom, exactly like the
              // preset tiles' bars.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  color: Colors.black.withValues(alpha: 0.65),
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

// The Text panel's Styles row — the video Text panel's tiles,
// unchanged in behaviour: one tile per built-in title RECIPE
// (models/title_style_preset.dart), each showing the word
// "Title" rendered by the title PNG renderer in that recipe,
// with the recipe's name under it. The samples render once (the
// recipes are constants); until one lands — and if one fails —
// the tile shows the word as plain text in the recipe's colour.
// Tapping applies the recipe; the panel keeps the edit's own
// animation, because a photo has no arrival (see the panel).
class _PhotoTitleStylePresetTiles extends StatefulWidget {
  const _PhotoTitleStylePresetTiles({
    required this.renderer,
    required this.onSelected,
  });

  // The PNG renderer the photo export itself uses.
  final TitlePngRenderer renderer;

  // Tapping a tile applies its recipe to the edit's title.
  final ValueChanged<TitleStylePreset> onSelected;

  @override
  State<_PhotoTitleStylePresetTiles> createState() =>
      _PhotoTitleStylePresetTilesState();
}

class _PhotoTitleStylePresetTilesState
    extends State<_PhotoTitleStylePresetTiles> {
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
  // its own temp file, swapping them in as they land.
  void _render() {
    for (final preset in titleStylePresets) {
      widget.renderer
          .render(
        settings: preset.applyTo(const TitleSettings(text: 'Title')),
        exportWidth: 360,
        // One file per recipe, named for it — a different prefix
        // from the video panel's, so the two never collide.
        outputPath: '${Directory.systemTemp.path}'
            '/editor_photo_preset_${preset.name.replaceAll(' ', '_')}.png',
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
    // Three tiles to a row, in the video tiles' shape.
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
  // stand-in) over the recipe's name. No selection outline: a
  // recipe is an action, not a state.
  Widget _tile(TitleStylePreset preset) {
    // This recipe's rendered sample, when it has landed.
    final path = _paths[preset.name];
    return InkWell(
      // A key so tests can address one recipe's tile directly.
      key: ValueKey<String>('photo-title-preset-${preset.name}'),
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
  // the sample word in the recipe's own colour and capitals.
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

// The Text panel's Effects row — the video Text panel's tiles,
// unchanged in behaviour: one tile per title EFFECT (TitleEffect),
// each showing the word "Title" rendered by the title PNG
// renderer with that effect on a plain white title. The samples
// render once (the base title is fixed); until one lands — and
// if one fails — the tile shows the word as plain text. The
// chosen tile stays marked (an effect is a state, not a
// recipe), and while the title is bent the tiles are disabled —
// a bent title draws no effect, and the panel prints that
// limit under the row.
class _PhotoTitleEffectTiles extends StatefulWidget {
  const _PhotoTitleEffectTiles({
    required this.renderer,
    required this.selected,
    required this.enabled,
    required this.onSelected,
  });

  // The PNG renderer the photo export itself uses.
  final TitlePngRenderer renderer;

  // The title's current effect — its tile stays marked.
  final TitleEffect selected;

  // False while the title is bent: the tiles show but don't tap.
  final bool enabled;

  // Tapping a tile chooses its effect (one commit).
  final ValueChanged<TitleEffect> onSelected;

  @override
  State<_PhotoTitleEffectTiles> createState() =>
      _PhotoTitleEffectTilesState();
}

class _PhotoTitleEffectTilesState extends State<_PhotoTitleEffectTiles> {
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
        // One file per effect, named for it — a different prefix
        // from the video panel's, so the two never collide.
        outputPath: '${Directory.systemTemp.path}'
            '/editor_photo_effect_${effect.name}.png',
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
    // Three tiles to a row, in the video tiles' shape. The
    // whole row dims while disabled — the bent state must read
    // as asleep, not broken.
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
      key: ValueKey<String>('photo-title-effect-${effect.name}'),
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
            // height the tile leaves it (as in the Styles tiles).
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

// The Text panel's style choices as LIVE preview chips — the
// video Text panel's widget, unchanged in behaviour: one chip per
// title style, each showing a small sample of the title (the words
// being edited, or "Title" while the field is empty) rendered by
// the title PNG renderer in that style and the currently chosen
// colour. Until a sample lands (and if one fails), the chip shows
// the words as plain text — it is never blank.
class _PhotoTitleStylePreviews extends StatefulWidget {
  const _PhotoTitleStylePreviews({
    required this.renderer,
    required this.sampleText,
    required this.color,
    this.customArgb,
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
  // samples draw with it, like the save does. Null = the
  // built-in colour alone.
  final int? customArgb;

  // The style currently stored on the edit (outlined chip).
  final TitleStyle selected;

  // Tapping a chip chooses its style.
  final ValueChanged<TitleStyle> onSelected;

  @override
  State<_PhotoTitleStylePreviews> createState() =>
      _PhotoTitleStylePreviewsState();
}

class _PhotoTitleStylePreviewsState extends State<_PhotoTitleStylePreviews> {
  // The rendered sample PNG path per style (absent = still
  // rendering, or the render failed and the text stand-in stays).
  final Map<TitleStyle, String> _paths = {};

  // The render inputs the current samples belong to: the words +
  // the colour. A change in either re-renders every chip.
  String _renderKey = '';

  // The identity of one round of renders.
  String get _key =>
      '${widget.sampleText}|${widget.color.name}|${widget.customArgb}';

  @override
  void initState() {
    super.initState();
    // Render the first round of samples right away.
    _render();
  }

  @override
  void didUpdateWidget(_PhotoTitleStylePreviews oldWidget) {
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
        ),
        exportWidth: 360,
        // One file per style + inputs, so the four renders of a
        // round never overwrite each other. (The inputs' hash only
        // needs to separate rounds within a session.)
        outputPath: '${Directory.systemTemp.path}'
            '/editor_photo_stylechip_${style.name}_${key.hashCode}.png',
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
    // True when this style is the edit's chosen one.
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
  Widget _standIn() {
    return Center(
      child: Text(
        widget.sampleText,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
    );
  }
}

// One saved look's tile in the photo Filters panel's My Looks
// shelf: the preset tiles' own shape — a live preview of the
// photo graded by the LOOK's whole recipe (the preview service's
// cache key covers the whole filter, so the tile renders once),
// the look's name in a bar at the bottom, a small ✕ at the
// top-right that opens the delete confirm (a long-press does the
// same), and a small share button at the top-left that sends the
// look out as a file (wave 35 — the ✕'s own pattern, mirrored).
// Stateful for the same reason the preset tiles are: the preview
// render is an async answer, guarded against stale answers by a
// load key.
class _PhotoMyLookTile extends StatefulWidget {
  const _PhotoMyLookTile({
    super.key,
    required this.look,
    required this.edit,
    required this.previews,
    required this.isSelected,
    required this.accent,
    required this.onTap,
    required this.onDelete,
    required this.onShare,
  });

  // The saved look this tile shows.
  final SavedLook look;

  // The photo edit whose picture the preview grades (the tile
  // renders it with THIS tile's look laid over it).
  final PhotoEdit edit;

  // The preview renderer (the screen's shared service).
  final PhotoPreviewService previews;

  // True when this look's recipe is the edit's applied grade.
  final bool isSelected;

  // The theme accent, for the selection outline.
  final Color accent;

  // Tapping the tile applies the look.
  final VoidCallback onTap;

  // The ✕ or a long-press: the delete confirm.
  final VoidCallback onDelete;

  // The share button: send this look out as a look file.
  final VoidCallback onShare;

  @override
  State<_PhotoMyLookTile> createState() => _PhotoMyLookTileState();
}

class _PhotoMyLookTileState extends State<_PhotoMyLookTile> {
  // The rendered preview picture. Null = not loaded yet, or no
  // preview could be made — the tile shows its name-only look.
  File? _preview;

  // The load identity the current preview belongs to, so a late
  // answer for an old state never overwrites a newer tile.
  String _loadKey = '';

  // The identity of one load: everything about the photo that
  // changes the tile's picture (the photo, its shape and turns,
  // the background fill — inherited by the tile's preview edit),
  // plus this tile's look.
  String _keyFor(PhotoEdit edit) =>
      '${edit.sourcePath}|${edit.canvas.name}|${edit.quarterTurns}|'
      '${edit.flipH}|${edit.background.fill.name}|'
      '${edit.background.colour.name}|'
      '${savedLookCacheKey(widget.look)}';

  @override
  void initState() {
    super.initState();
    // Start pulling this tile's preview right away.
    _load();
  }

  @override
  void didUpdateWidget(_PhotoMyLookTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A different photo (or the same photo re-shaped/re-turned,
    // or a different look under this tile): load the new picture.
    if (_keyFor(widget.edit) != _loadKey) _load();
  }

  // Asks the service for this tile's preview: the photo graded
  // with THIS look's whole recipe — what tapping the tile will
  // actually apply (preset tiles sell a preset; a saved look
  // sells itself, intensity and adjustments included).
  void _load() {
    // Remember which state this load answers for.
    final key = _keyFor(widget.edit);
    _loadKey = key;
    // Back to "not loaded yet" while the new preview comes.
    _preview = null;
    // The tile's own preview edit: the photo as it stands, with
    // this look as its grade. The look's shut eyes are cleared
    // for the candidate, like the preset tiles (wave 47): the
    // eye rests the current look, not this saved one.
    final tileEdit = widget.edit.copyWith(
      filter: widget.look.filter,
      disabledSteps: widget.edit.disabledSteps.difference(photoLookSteps),
    );
    widget.previews.previewFor(tileEdit).then((file) {
      // A newer load (or a disposed tile) makes this answer stale.
      if (!mounted || _loadKey != key) return;
      setState(() => _preview = file);
    });
  }

  @override
  Widget build(BuildContext context) {
    // The rendered preview, when one has landed.
    final preview = _preview;
    return InkWell(
      onTap: widget.onTap,
      // A long-press is the tile's second delete door (the ✕ is
      // the first), for fingers that miss small buttons.
      onLongPress: widget.onDelete,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        decoration: BoxDecoration(
          // The panel's neutral fill until the picture covers it.
          color: Colors.white10,
          border: Border.all(
            color: widget.isSelected ? widget.accent : Colors.white24,
            width: widget.isSelected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: ClipRRect(
          // The picture, the name bar and the ✕ follow the
          // tile's rounding.
          borderRadius: BorderRadius.circular(9),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // The graded photo itself, cropped to fill the tile.
              if (preview != null)
                Image.file(
                  preview,
                  fit: BoxFit.cover,
                  // A preview file that vanished or cannot decode
                  // shows as the plain tile, never an error box.
                  errorBuilder: (_, _, _) =>
                      const ColoredBox(color: Colors.white10),
                ),
              // The name bar: the look's name on a dark strip at
              // the tile's bottom.
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  color: Colors.black.withValues(alpha: 0.65),
                  child: Text(
                    widget.look.name,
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
// controller is born and disposed with the dialog (the video
// screen's name dialog is its twin — the two editors' shelves are
// one shelf, so their dialogs say the same words).
class _NamePhotoLookDialog extends StatefulWidget {
  // The name the field starts with ("My Look N").
  final String suggestedName;

  const _NamePhotoLookDialog({required this.suggestedName});

  @override
  State<_NamePhotoLookDialog> createState() => _NamePhotoLookDialogState();
}

class _NamePhotoLookDialogState extends State<_NamePhotoLookDialog> {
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

// The "Save edit as file" name dialog (wave 38): one field,
// prefilled with the default "My Edit". Its own StatefulWidget
// so the text controller is born and disposed with the dialog —
// the look name dialog above is its twin, for the whole edit.
class _NamePhotoEditDialog extends StatefulWidget {
  // The name the field starts with ("My Edit").
  final String suggestedName;

  const _NamePhotoEditDialog({required this.suggestedName});

  @override
  State<_NamePhotoEditDialog> createState() => _NamePhotoEditDialogState();
}

class _NamePhotoEditDialogState extends State<_NamePhotoEditDialog> {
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
      title: const Text('Save edit as file'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Edit name'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          // Save hands the typed name back to the caller (a blank
          // name keeps the default — the caller decides).
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
