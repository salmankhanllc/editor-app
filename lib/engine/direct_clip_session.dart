// direct_clip_session.dart — Make Clips' memory on
// disk (wave 82): the session store that keeps one
// Make Clips visit — its analysis, the user's ticks and
// title edits, and every finished clip — written down
// AS IT HAPPENS, plus the step log the flow leaves
// behind while it works.
//
// WHY THIS EXISTS. On the feature's first real-phone
// run (v2.4.2) the app closed by itself mid-batch and,
// on reopening, EVERYTHING was gone: the analysis, the
// list, the finished clips. The clips' files were
// safely on disk the whole time — what vanished was the
// sheet's in-memory list pointing at them, and with it
// any way for the user (or for us) to know what had
// happened. So the visit now persists itself:
//
//   * The SESSION (this file's DirectClipSession) is
//     saved the moment the analysis lands, again on
//     every tick / title / count change, and again the
//     moment each clip finishes. When the sheet opens
//     over the same video and finds a session, it
//     restores the list, the ticks, the titles and the
//     finished clips — the user carries on where they
//     left off instead of starting over.
//   * The LOG (plain lines in session_log.txt, written
//     through appendLog) records the batch's steps as
//     they START: analysis, then per clip — face check,
//     cut, layout, drawing, making, saved. A native
//     death leaves no error anywhere else; the log's
//     last line is the evidence of exactly where it
//     stopped, and the sheet turns an unfinished batch
//     in the log into its recovery line (see
//     directClipRecoveryLine below).
//
// The store is a safety net, never a gate: every read
// and write swallows its own failures (a full disk, a
// folder that cannot be asked for) and the flow then
// simply behaves the way it did before wave 82 — in
// memory only. A broken memory must never break the
// feature it protects.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../models/direct_clip.dart';

/// One finished clip's place in a session: the clip
/// itself, the moment it was made from (by the moment's
/// start, in milliseconds — the key the restore matches
/// made clips back to their moments with), and whether
/// the user has already used it in this home.
class DirectClipMadeEntry {
  /// The source moment's start, in milliseconds.
  final int momentStartMs;

  /// The finished clip.
  final MadeClip clip;

  /// True when the clip's Use button has been tapped.
  final bool used;

  const DirectClipMadeEntry({
    required this.momentStartMs,
    required this.clip,
    required this.used,
  });

  /// This entry as plain JSON-able values.
  Map<String, Object?> toJson() => {
    'momentStartMs': momentStartMs,
    'used': used,
    'clip': clip.toJson(),
  };

  /// An entry read back from [toJson]'s values.
  factory DirectClipMadeEntry.fromJson(Map<String, Object?> json) {
    return DirectClipMadeEntry(
      momentStartMs: (json['momentStartMs'] as num?)?.toInt() ?? 0,
      used: json['used'] as bool? ?? false,
      clip: MadeClip.fromJson(
        ((json['clip'] as Map?) ?? const {}).cast<String, Object?>(),
      ),
    );
  }
}

/// One Make Clips visit, whole: which video it belongs
/// to, the analysis it stands on, and everything the
/// user has done to the list since (see the file
/// header for when it is written).
class DirectClipSession {
  /// The video the visit belongs to. A session found
  /// for any other video is not this visit's to restore
  /// (the store holds ONE session — the latest visit).
  final String sourcePath;

  /// The video's facts as the sheet was handed them
  /// (kept so a restore can sanity-check the match).
  final int sourceDurationMs;
  final int sourceWidth;
  final int sourceHeight;

  /// The listening language's tag (CaptionLanguage.tag)
  /// the analysis was made in.
  final String languageTag;

  /// The Make Clips style the visit stands on (wave
  /// 85): a built-in style's id, the brand id when the
  /// clips wear the user's kit, or null — a session
  /// saved before styles existed, which the sheet
  /// reads as its own default standing (the kit when
  /// one stands, Classic otherwise).
  final String? styleId;

  /// Whether the visit's "Cut the pauses" toggle
  /// stands on (wave 87): the sheet restores it like
  /// every other choice on the sheet. A session saved
  /// before the toggle existed reads as OFF — the
  /// standing default.
  final bool tightenPauses;

  /// Whether the visit's "Fact card" toggle stands
  /// on (wave 88): restored like every other choice.
  /// A session saved before the toggle existed reads
  /// as OFF — the standing default.
  final bool factCard;

  /// Whether the visit's "Hook teaser" toggle stands
  /// on (wave 89): restored like every other choice.
  /// A session saved before the toggle existed reads
  /// as OFF — the standing default.
  final bool hookTeaser;

  /// Whether the visit's "End card" toggle stands on
  /// (wave 89): restored like every other choice. A
  /// session saved before the toggle existed reads
  /// as OFF — the standing default.
  final bool endCard;

  /// Whether the visit's captions stand in the
  /// CENTRE (wave 90): the sheet's captions choice,
  /// restored like every other choice. False — a
  /// session saved before the choice existed
  /// included — is the standing place.
  final bool captionCentre;

  /// The visit's Layout choice (wave 91), as the
  /// DirectClipLayoutChoice's name ('auto',
  /// 'followFace', 'fullFrame'): restored like every
  /// other choice. A session saved before the choice
  /// existed reads as 'auto' — the standing layout.
  final String layoutChoice;

  /// The analysis the list stands on.
  final DirectClipAnalysis analysis;

  /// How many moments the list was showing.
  final int count;

  /// The ticked moments, by start (milliseconds).
  final Set<int> tickedStartsMs;

  /// The title fields' words, by moment start
  /// (milliseconds) — the user's edits, not the
  /// proposals (a moment absent here wears its proposed
  /// title, which the analysis already carries).
  final Map<int, String> titles;

  /// The finished clips, in the order they were made.
  final List<DirectClipMadeEntry> made;

  const DirectClipSession({
    required this.sourcePath,
    required this.sourceDurationMs,
    required this.sourceWidth,
    required this.sourceHeight,
    required this.languageTag,
    this.styleId,
    this.tightenPauses = false,
    this.factCard = false,
    this.hookTeaser = false,
    this.endCard = false,
    this.captionCentre = false,
    this.layoutChoice = 'auto',
    required this.analysis,
    required this.count,
    required this.tickedStartsMs,
    required this.titles,
    required this.made,
  });

  /// This session as plain JSON-able values.
  Map<String, Object?> toJson() => {
    'sourcePath': sourcePath,
    'sourceDurationMs': sourceDurationMs,
    'sourceWidth': sourceWidth,
    'sourceHeight': sourceHeight,
    'languageTag': languageTag,
    'styleId': styleId,
    'tightenPauses': tightenPauses,
    'factCard': factCard,
    'hookTeaser': hookTeaser,
    'endCard': endCard,
    'captionCentre': captionCentre,
    'layoutChoice': layoutChoice,
    'count': count,
    'tickedStartsMs': tickedStartsMs.toList(),
    'titles': {for (final entry in titles.entries) '${entry.key}': entry.value},
    'made': [for (final entry in made) entry.toJson()],
    'analysis': analysis.toJson(),
  };

  /// A session read back from [toJson]'s values.
  factory DirectClipSession.fromJson(Map<String, Object?> json) {
    // The stored titles, their millisecond keys parsed
    // back (an unparseable key is dropped, never fatal).
    final titles = <int, String>{};
    final storedTitles = (json['titles'] as Map?) ?? const {};
    for (final entry in storedTitles.entries) {
      final key = int.tryParse('${entry.key}');
      if (key != null) titles[key] = '${entry.value}';
    }
    return DirectClipSession(
      sourcePath: json['sourcePath'] as String? ?? '',
      sourceDurationMs: (json['sourceDurationMs'] as num?)?.toInt() ?? 0,
      sourceWidth: (json['sourceWidth'] as num?)?.toInt() ?? 0,
      sourceHeight: (json['sourceHeight'] as num?)?.toInt() ?? 0,
      languageTag: json['languageTag'] as String? ?? 'en',
      // A session saved before styles existed has no
      // style id: null, which the sheet reads as its
      // default standing (see the field's note).
      styleId: json['styleId'] as String?,
      // A session saved before the toggle existed has
      // no such key: OFF, its standing default.
      tightenPauses: json['tightenPauses'] as bool? ?? false,
      // The Fact card toggle (wave 88): the same rule.
      factCard: json['factCard'] as bool? ?? false,
      // The Hook teaser and End card toggles (wave
      // 89): the same rule.
      hookTeaser: json['hookTeaser'] as bool? ?? false,
      endCard: json['endCard'] as bool? ?? false,
      // The captions choice (wave 90): the same rule.
      captionCentre: json['captionCentre'] as bool? ?? false,
      // The Layout choice (wave 91): the same rule —
      // no key reads as 'auto', the standing layout.
      layoutChoice: json['layoutChoice'] as String? ?? 'auto',
      count: (json['count'] as num?)?.toInt() ?? 3,
      tickedStartsMs: {
        for (final value in (json['tickedStartsMs'] as List?) ?? const [])
          (value as num).toInt(),
      },
      titles: titles,
      made: [
        for (final entry in (json['made'] as List?) ?? const [])
          DirectClipMadeEntry.fromJson((entry as Map).cast<String, Object?>()),
      ],
      analysis: DirectClipAnalysis.fromJson(
        ((json['analysis'] as Map?) ?? const {}).cast<String, Object?>(),
      ),
    );
  }
}

/// What every session store must be able to do. Every
/// method is best-effort (see the file header): load
/// answers null when there is nothing (readable) to
/// restore, and the writes simply do not happen when
/// they cannot.
abstract class DirectClipSessionStore {
  /// The stored session, or null when none stands (or
  /// the stored one cannot be read back).
  Future<DirectClipSession?> load();

  /// Writes [session] down, replacing the stored one.
  Future<void> save(DirectClipSession session);

  /// Starts the step log over: the old visit's log is
  /// retired (a new analysis begins a new story).
  Future<void> startLog();

  /// Adds one line to the step log.
  Future<void> appendLog(String line);

  /// The step log's lines, oldest first (empty when no
  /// log stands or it cannot be read).
  Future<List<String>> readLog();
}

/// Picks the platform's store: the app-files
/// implementation below.
DirectClipSessionStore createDefaultDirectClipSessionStore() =>
    AppDirectClipSessionStore();

/// The production store: session.json and
/// session_log.txt inside the files folder's
/// direct_clips subfolder — the same home the finished
/// clips live in, so the memory sits with what it
/// remembers. The folder is asked from the platform
/// through the "editor/storage" channel, the services'
/// own route (tests inject their answer instead).
class AppDirectClipSessionStore implements DirectClipSessionStore {
  /// The platform channel that answers the app's
  /// folders. The name must match MainActivity.kt
  /// exactly.
  static const MethodChannel _channel = MethodChannel('editor/storage');

  /// The files-folder answer, injected by tests (null =
  /// ask the platform).
  final Future<String?> Function()? _filesDirOverride;

  AppDirectClipSessionStore({Future<String?> Function()? filesDirPath})
    : _filesDirOverride = filesDirPath;

  /// The app's private files folder, asked from the
  /// platform (null when it cannot be answered — every
  /// method then quietly does nothing).
  Future<String?> _filesDir() async {
    if (_filesDirOverride != null) return _filesDirOverride();
    try {
      return await _channel.invokeMethod<String>('filesDirPath');
    } catch (_) {
      return null;
    }
  }

  /// The direct-clips folder, created when missing;
  /// null when the files folder itself is unknown.
  Future<Directory?> _folder() async {
    final files = await _filesDir();
    if (files == null) return null;
    final folder = Directory('$files/direct_clips');
    await folder.create(recursive: true);
    return folder;
  }

  @override
  Future<DirectClipSession?> load() async {
    try {
      final folder = await _folder();
      if (folder == null) return null;
      final file = File('${folder.path}/session.json');
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      return DirectClipSession.fromJson(decoded.cast<String, Object?>());
    } catch (_) {
      // A memory that cannot be read is no memory.
      return null;
    }
  }

  @override
  Future<void> save(DirectClipSession session) async {
    try {
      final folder = await _folder();
      if (folder == null) return;
      await File('${folder.path}/session.json')
          .writeAsString(jsonEncode(session.toJson()));
    } catch (_) {
      // Best-effort (see the file header).
    }
  }

  @override
  Future<void> startLog() async {
    try {
      final folder = await _folder();
      if (folder == null) return;
      await File('${folder.path}/session_log.txt').writeAsString('');
    } catch (_) {
      // Best-effort (see the file header).
    }
  }

  @override
  Future<void> appendLog(String line) async {
    try {
      final folder = await _folder();
      if (folder == null) return;
      await File('${folder.path}/session_log.txt')
          .writeAsString('$line\n', mode: FileMode.append);
    } catch (_) {
      // Best-effort (see the file header).
    }
  }

  @override
  Future<List<String>> readLog() async {
    try {
      final folder = await _folder();
      if (folder == null) return const [];
      final file = File('${folder.path}/session_log.txt');
      if (!await file.exists()) return const [];
      final text = await file.readAsString();
      return [
        for (final line in text.split('\n'))
          if (line.trim().isNotEmpty) line.trim(),
      ];
    } catch (_) {
      return const [];
    }
  }
}

/// The step keys the sheet's log lines carry, with the
/// plain phrase each becomes in the recovery line.
const Map<String, String> _stepPhrases = {
  'face': 'looking for a face in',
  'cut': 'cutting out',
  'layout': 'stacking the face layout for',
  'draw': 'drawing the title and captions for',
  'make': 'making',
  'working': 'preparing',
  'finishing': 'finishing',
};

/// Reads a step log (see the file header for its
/// grammar) and answers the sheet's recovery line when
/// the log's last batch never finished — or null when
/// the log shows a batch that ended properly (or no
/// batch at all). [finishedCount] is how many clips the
/// restored session holds as made, and [remainingCount]
/// how many ticked moments still wait to be made; both
/// shape the line's second sentence, which must be true.
String? directClipRecoveryLine(
  List<String> logLines, {
  required int finishedCount,
  required int remainingCount,
}) {
  // The last batch's start (a log can hold several
  // visits' lines when a sheet was closed mid-story
  // and reopened — only the LAST batch can dangle).
  var batchStart = -1;
  var batchSize = 0;
  for (var i = 0; i < logLines.length; i++) {
    final match = RegExp(r'^batch started: (\d+)').firstMatch(logLines[i]);
    if (match != null) {
      batchStart = i;
      batchSize = int.parse(match.group(1)!);
    }
  }
  if (batchStart < 0) return null;
  // A batch that announced its own end did not stop
  // mid-way — nothing to recover.
  for (var i = batchStart + 1; i < logLines.length; i++) {
    if (logLines[i] == 'batch finished' || logLines[i] == 'batch stopped') {
      return null;
    }
  }
  // The dangling step: the last per-clip step line
  // whose clip never answered saved/failed after it.
  final stepPattern = RegExp(r'^clip (\d+) of (\d+): (\w+)$');
  int? stoppedClip;
  var stoppedStep = 'finishing';
  for (var i = batchStart + 1; i < logLines.length; i++) {
    final match = stepPattern.firstMatch(logLines[i]);
    if (match == null) continue;
    final step = match.group(3)!;
    if (_stepPhrases.containsKey(step)) {
      // A step STARTED: it dangles unless its outcome
      // line stands later (checked below).
      stoppedClip = int.parse(match.group(1)!);
      stoppedStep = step;
    } else if (step == 'saved' || step == 'failed') {
      // This clip answered: nothing before it dangles
      // for THIS clip (an earlier clip's step was
      // answered by its own outcome line already).
      if (stoppedClip == int.parse(match.group(1)!)) {
        stoppedClip = null;
        stoppedStep = 'finishing';
      }
    }
  }
  // Where it stopped, in the log's own numbering (the
  // finishing case: after the last clip's outcome,
  // before the batch's end line).
  final clipNumber = stoppedClip ?? batchSize;
  if (clipNumber <= 0) return null;
  final phrase = _stepPhrases[stoppedStep] ?? 'preparing';
  // The second sentence, shaped by what actually
  // stands (see the parameters): it must be TRUE.
  final String tail;
  if (finishedCount == 0) {
    tail =
        'No clips had been finished — the moments '
        'are still ticked below, so tap Make to try again.';
  } else if (remainingCount == 0) {
    tail = finishedCount == 1
        ? 'The finished clip is saved below — every '
              'clip was made.'
        : 'The $finishedCount finished clips are saved '
              'below — every clip was made.';
  } else {
    tail = finishedCount == 1
        ? 'The finished clip is saved below — the rest '
              'are still ticked, so tap Make to carry on.'
        : 'The $finishedCount finished clips are saved '
              'below — the rest are still ticked, so tap '
              'Make to carry on.';
  }
  return 'Last time, making clips stopped while $phrase '
      'clip $clipNumber of $batchSize. $tail';
}
