// export_preset.dart — named EXPORT PRESETS: a small set of
// export choices (frame size, quality, loudness even-out and a
// file-name pattern) saved under a name and applied to ONE
// export at a time (v2.2.0 wave 27 — the Movie Render Queue
// lesson from the teardown pool: a render queue's rows are
// named presets, and picking one must never rewrite the project
// it renders).
//
// A preset is an OVERRIDE DELTA, never a snapshot of the
// project: every field except the identity (id, name, kind) and
// the file-name pattern is nullable, and null means "use the
// project's own setting". Applying a preset therefore produces
// a throwaway VIEW of the project (see projectForExport) plus
// an optional canvas size override for the command builder —
// the project itself is never modified, so an export through a
// preset leaves every Size / Quality choice exactly as the user
// left it (the Export panel prints that promise under the
// preset row).
//
// Three built-in presets ship as DATA in this file (they are
// never written to the user's store): "For TikTok", "For
// WhatsApp" and "Small file". The user's own presets live in
// storage/export_preset_store.dart.

import 'project.dart';

// Which of the Export panel's renders a preset was saved for:
// the main video export, the fast draft, the GIF, or the
// audio-only save (the wave-14 shelf kinds). The kind rides in
// the preset's save and in the {kind} file-name token; the
// panel applies a selected preset's DELTAS to whichever render
// the user starts, so the kind is the preset's home — the
// render it was written down for — not a lock on the others.
enum ExportPresetKind { video, draft, gif, audioOnly }

// One named export preset: an identity, a home kind, three
// nullable override knobs, and the pattern its files are named
// by. Immutable, like every model in this app.
class ExportPreset {
  // The preset's identity: 'builtin-…' for the three shipped
  // presets, 'user-<milliseconds>' for the user's own. Deletes
  // and selection match on this alone.
  final String id;

  // The name on the preset's chip — and what the {preset}
  // file-name token writes.
  final String name;

  // The render kind this preset was saved for (see the enum).
  final ExportPresetKind kind;

  // The frame size this export renders at, in pixels — null =
  // the project's own canvas (its shape AND its quality step).
  // A size, not a canvas preset, because a preset is written
  // down for a destination ("1080x1920 for TikTok"), and a
  // destination does not change when the project does.
  final ({int width, int height})? canvasSize;

  // The quality step this export renders at — null = the
  // project's own quality. (The step drives the encoder's CRF
  // and, when canvasSize is null, the canvas size too — exactly
  // as it does for the project itself.)
  final ExportQuality? quality;

  // Whether this export evens out its loudness — null = the
  // project's own even-out choice.
  final bool? evenOutLoudness;

  // The pattern exported files are named by, with words in
  // braces replaced at export time (see renderExportFilename):
  // {project} {date} {time} {preset} {kind}. A word in braces
  // the renderer does not know stays in the name as-is — the
  // save dialog warns about it before the preset is kept (see
  // unknownExportTokens).
  final String filenamePattern;

  const ExportPreset({
    required this.id,
    required this.name,
    required this.kind,
    this.canvasSize,
    this.quality,
    this.evenOutLoudness,
    this.filenamePattern = defaultFilenamePattern,
  });

  // The pattern a new user preset starts with, and the pattern
  // a save with a missing/blank one reads back as: the project,
  // the preset and the date — enough to tell exports apart in
  // the Gallery without a clock-watching name.
  static const String defaultFilenamePattern =
      '{project}_{preset}_{date}';

  // True for the three shipped presets: they are data in this
  // file, never stored, and the panel never offers to delete
  // them.
  bool get isBuiltIn => id.startsWith('builtin-');

  // The three built-in presets, in the order the Export panel's
  // row shows them (the user's own follow, newest first).
  static const List<ExportPreset> builtIns = [
    forTikTok,
    forWhatsApp,
    smallFile,
  ];

  // "For TikTok": the tall 9:16 frame at the full 1080p size,
  // the sharp quality step, and the loudness even-out ON —
  // TikTok re-levels quiet uploads anyway, so the export goes
  // out at the platform's own -14 LUFS (see the builder).
  static const ExportPreset forTikTok = ExportPreset(
    id: 'builtin-tiktok',
    name: 'For TikTok',
    kind: ExportPresetKind.video,
    canvasSize: (width: 1080, height: 1920),
    quality: ExportQuality.p1080,
    evenOutLoudness: true,
  );

  // "For WhatsApp": the project's own frame (WhatsApp shows the
  // shape it is given), the smaller-file quality step — the
  // app's two steps are 720p and 1080p, and "medium" here is
  // the 720p step, the one whose files stay easy to send — and
  // the even-out ON, so voices land at one clear level.
  static const ExportPreset forWhatsApp = ExportPreset(
    id: 'builtin-whatsapp',
    name: 'For WhatsApp',
    kind: ExportPresetKind.video,
    quality: ExportQuality.p720,
    evenOutLoudness: true,
  );

  // "Small file": the project's own shape at the 720p quality
  // step (a 720p-height canvas for a landscape project, the
  // 720p portrait frame for a tall one — the step follows the
  // project's shape, which is why no fixed size is stored) and
  // the even-out OFF: the smallest, plainest render.
  static const ExportPreset smallFile = ExportPreset(
    id: 'builtin-small',
    name: 'Small file',
    kind: ExportPresetKind.video,
    quality: ExportQuality.p720,
    evenOutLoudness: false,
  );

  // The project an export through this preset renders: a copy
  // carrying the preset's quality and even-out choices where
  // the preset makes them, and the project's own where it does
  // not (the delta rule). The canvas size is NOT folded in
  // here — a Project cannot hold an arbitrary frame size, so
  // the caller hands canvasSize to the command builder as its
  // canvas override (the draft flow's own route since wave 14).
  //
  // A preset that overrides neither quality nor even-out
  // returns the project ITSELF (the identical object), so
  // callers keyed on project identity — the sound check's
  // staleness rule — are never disturbed by a canvas-only or
  // name-only preset.
  Project projectForExport(Project project) {
    // Nothing to fold in: the project passes through untouched.
    if (quality == null && evenOutLoudness == null) return project;
    // The view: only the named knobs differ from the project.
    return project.copyWith(
      quality: quality ?? project.quality,
      evenOutLoudness: evenOutLoudness ?? project.evenOutLoudness,
    );
  }

  // This preset as a plain JSON map for the store's save: the
  // identity, the kind by name, each nullable knob present-or-
  // null (the key stays, so the map's shape never changes), the
  // canvas size as a small width/height map, and the pattern.
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'kind': kind.name,
      // The size as its own map, or null for "project's own".
      'canvasSize': canvasSize == null
          ? null
          : {'width': canvasSize!.width, 'height': canvasSize!.height},
      // The quality by enum name, or null for "project's own".
      'quality': quality?.name,
      'evenOutLoudness': evenOutLoudness,
      'filenamePattern': filenamePattern,
    };
  }

  // Rebuilds one preset from its stored map, the lenient way
  // every reader of a save in this app works: an entry that is
  // not a map, or lacks a usable id or name, answers null (the
  // store skips it); everything else degrades knob by knob — an
  // unknown kind reads as the main video kind, an unknown
  // quality or a misshapen size reads as "project's own", a
  // missing pattern reads as the default pattern. Never throws.
  static ExportPreset? tryParse(Object? value) {
    try {
      // The entry must be a map at all.
      if (value is! Map) return null;
      // The identity: a non-blank id string is required (a
      // preset without one could never be selected or deleted
      // reliably).
      final id = value['id'];
      if (id is! String || id.trim().isEmpty) return null;
      // The name: a non-blank string is required (its chip and
      // its {preset} token both speak it).
      final name = value['name'];
      if (name is! String || name.trim().isEmpty) return null;
      // The kind by name; an unknown or missing name reads as
      // the main video kind (the kind every panel save writes).
      var kind = ExportPresetKind.video;
      for (final candidate in ExportPresetKind.values) {
        if (candidate.name == value['kind']) kind = candidate;
      }
      // The canvas size: a map with two positive ints, else
      // "project's own".
      ({int width, int height})? canvasSize;
      final rawSize = value['canvasSize'];
      if (rawSize is Map) {
        final width = rawSize['width'];
        final height = rawSize['height'];
        if (width is int && height is int && width > 0 && height > 0) {
          canvasSize = (width: width, height: height);
        }
      }
      // The quality by enum name; unknown reads as null
      // ("project's own").
      ExportQuality? quality;
      for (final candidate in ExportQuality.values) {
        if (candidate.name == value['quality']) quality = candidate;
      }
      // The even-out choice: a bool, else null.
      final rawEvenOut = value['evenOutLoudness'];
      // The pattern: a non-blank string, else the default.
      final rawPattern = value['filenamePattern'];
      return ExportPreset(
        id: id,
        name: name,
        kind: kind,
        canvasSize: canvasSize,
        quality: quality,
        evenOutLoudness: rawEvenOut is bool ? rawEvenOut : null,
        filenamePattern: rawPattern is String && rawPattern.trim().isNotEmpty
            ? rawPattern
            : defaultFilenamePattern,
      );
    } catch (_) {
      // Any failure at all means "not a preset", never a crash.
      return null;
    }
  }

  // True when [other] is the same preset — matched on the id
  // alone, the store's delete key (two presets may share a name
  // and a recipe; they never share an id).
  bool samePresetAs(ExportPreset other) => id == other.id;
}

// ── File-name patterns ────────────────────────────────────────

// The words in braces a pattern may use, mapped to what they
// mean in plain words — the save dialog prints this list, and
// unknownExportTokens judges against exactly this set.
const Map<String, String> exportTokenMeanings = {
  'project': 'the project\u2019s name',
  'date': 'the date, like 20261130',
  'time': 'the time, like 224501',
  'preset': 'the preset\u2019s name',
  'kind': 'the kind of file (video, draft, gif, audioOnly)',
};

// Finds every "{...}" word in [pattern], in the order written.
// Shared by the renderer (which replaces the known ones) and
// by unknownExportTokens (which reports the rest).
final RegExp _tokenPattern = RegExp(r'\{([^{}]*)\}');

// The "{...}" words in [pattern] the renderer does NOT know,
// in the order written, each with its braces on (exactly as
// the user typed it) — the save dialog prints one warning line
// per word: "Unknown word in braces: {foo} — it will stay in
// the name as-is." Known words and brace-free text never
// appear here.
List<String> unknownExportTokens(String pattern) {
  // The unknown words, in order, duplicates kept once (the
  // same typo twice needs one warning, not two).
  final unknown = <String>[];
  for (final match in _tokenPattern.allMatches(pattern)) {
    // The word inside the braces.
    final word = match.group(1)!;
    // A known word is the renderer's business, not a warning.
    if (exportTokenMeanings.containsKey(word)) continue;
    // The word as typed, braces on — what the warning quotes.
    final typed = match.group(0)!;
    if (!unknown.contains(typed)) unknown.add(typed);
  }
  return unknown;
}

// One rendered file name: the name itself (sanitised, with the
// extension on) and the unknown "{...}" words that stayed in
// it as-is, for any caller that wants to report them.
class RenderedExportName {
  // The finished display name, e.g. "My_Project_For_TikTok_20261130.mp4".
  final String name;

  // The unknown tokens left in the name, as typed ("{foo}").
  final List<String> unknownTokens;

  const RenderedExportName(this.name, this.unknownTokens);
}

// Renders [pattern] into the display name one export is saved
// under: the known tokens are replaced ({project} with
// [projectName], {preset} with [presetName], {kind} with the
// render kind's name, {date}/{time} with [when] in the dated
// names' own formats — yyyyMMdd and HHmmss), unknown tokens
// stay exactly as typed, the whole is then sanitised for the
// Gallery, and [extension] (no dot) is put on the end unless
// the name already wears it.
//
// Sanitising: every character that is not a letter, a digit,
// a dot, a dash, an underscore or a brace becomes an
// underscore — so a project named "a/b: c" can never smuggle
// a path separator (or a space) into the Gallery name, and an
// unknown token's braces survive, as promised ("it will stay
// in the name as-is").
RenderedExportName renderExportFilename({
  required String pattern,
  required String projectName,
  required String presetName,
  required ExportPresetKind kind,
  required DateTime when,
  required String extension,
}) {
  // Two-digit padding for the date/time fields (the dated
  // names' own habit in media_saver.dart, kept identical so a
  // pattern name and a fallback name read the same way).
  String two(int value) => value.toString().padLeft(2, '0');
  // The token values, by word.
  final values = <String, String>{
    'project': projectName,
    'preset': presetName,
    'kind': kind.name,
    'date': '${when.year}${two(when.month)}${two(when.day)}',
    'time': '${two(when.hour)}${two(when.minute)}${two(when.second)}',
  };
  // Replace the known tokens; an unknown one is copied over
  // untouched (and reported by unknownExportTokens, which the
  // result carries).
  final replaced = pattern.replaceAllMapped(_tokenPattern, (match) {
    // The replacement, or the token itself when unknown.
    return values[match.group(1)] ?? match.group(0)!;
  });
  // Sanitise for the Gallery (see the note above): anything
  // outside the safe set becomes an underscore.
  final sanitised = replaced.replaceAll(RegExp(r'[^A-Za-z0-9._\-{}]'), '_');
  // The extension: appended unless the name already ends with
  // it (a pattern may spell ".mp4" itself — never doubled).
  final dotted = '.$extension';
  final name = sanitised.toLowerCase().endsWith(dotted.toLowerCase())
      ? sanitised
      : '$sanitised$dotted';
  return RenderedExportName(name, unknownExportTokens(pattern));
}
