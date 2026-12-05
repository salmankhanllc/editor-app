// ask_commands.dart — the Ask panel's command set and
// its intent matcher (wave 77).
//
// What Ask is, in plain words: the user types a job in
// their own words ("remove the pauses", "add captions",
// "make it louder") and Ask opens the app's REAL tool
// for that job — the same sheets and panels the buttons
// open, with the same confirmations (a tool that lists
// its changes still lists them; Ask never applies
// anything itself and never skips a review).
//
// How it works: a LOCAL matcher over the fixed command
// set defined in this file. There is no AI model, no
// network call and no key involved — the matching is
// keyword/phrase patterns over word tokens, scored by
// how specific the matched phrase is. Because the set
// is fixed, the panel can (and does) show the user the
// whole list of jobs Ask understands; a request outside
// the set gets an honest "not one of my quick commands"
// answer in the sheet, never a made-up result.
//
// This file is pure Dart (no Flutter imports) so the
// matching is unit-tested directly, and the sheet
// (ui/ask_sheet.dart) stays a thin display over it.

// One job Ask can route to. The values are stable —
// they are handed between the Home shell and the
// editor (an intent chosen on Home rides into the
// editor it opens) — so they are only ever ADDED to,
// never renamed.
enum AskIntent {
  // Perfect Cuts (wave 75): pauses, repeated lines and
  // bad takes, listed for the user's OK before cutting.
  perfectCuts,

  // Cut Silences: the Audio panel's silence list, cut
  // only where the user ticks.
  cutSilences,

  // Auto Captions (wave 68): on-device listening writes
  // the caption lines.
  autoCaptions,

  // The Captions panel: edit, style or remove the
  // caption lines that stand.
  editCaptions,

  // Auto SFX (wave 76): suggested sounds at the good
  // moments, placed only where the user ticks.
  autoSfx,

  // The Sound effects library (wave 70): browse and
  // add one sound at the playhead.
  sfxLibrary,

  // The Post Generator (wave 74): a draft post —
  // picture, words and hashtags — from this video.
  postGenerator,

  // Person Cutout (wave 73): keep the person in the
  // selected clip, swap the background.
  personCutout,

  // The Audio panel's volume slider and sound fixes.
  volume,

  // The Audio panel's Add music row.
  music,

  // The Export flow: render the video with the Export
  // panel's settings.
  export,

  // Undo the last change (runs in place; the Ask sheet
  // stays open and reports what happened).
  undo,

  // Redo the change Undo took back (also in place).
  redo,

  // PlayCut (the Clipper): a new project from a stream
  // link. A Home door — inside a project it cannot run,
  // and the editor's Ask says so instead of pretending.
  clipper,

  // The Teleprompter: record yourself reading a
  // script. Also a Home door, like PlayCut.
  teleprompter,
}

// One command in Ask's set: the intent it routes to,
// the words it answers to, and the sentences the panel
// speaks about it. Immutable; the whole set stands in
// [askCommands] below.
class AskCommand {
  // The job this command routes to.
  final AskIntent intent;

  // The command's name — the tool's own name, as the
  // panel's command list shows it ("Perfect Cuts").
  final String name;

  // One plain line saying what the command does, for
  // the panel's visible command list.
  final String blurb;

  // The example wording that stands in the input when
  // the user taps this command's chip or list row — a
  // real sentence the matcher itself matches, so what
  // the user sees is exactly what Ask understood.
  final String example;

  // The chip's short label, or null when this command
  // has no quick chip (it still stands in the list).
  final String? chipLabel;

  // The phrases this command answers to. Each phrase is
  // matched over word tokens (see matchAskCommand): a
  // phrase matches when its words appear in the typed
  // sentence IN ORDER (words may stand between them),
  // and longer phrases outrank shorter ones — which is
  // what keeps "edit the captions" away from Auto
  // Captions and "download this youtube video" away
  // from Export.
  final List<String> phrases;

  // The sentence shown back before the command runs:
  // what Ask will open, and the promise that tool
  // keeps ("I'll open Perfect Cuts — it lists … and
  // cuts only the ones you tick"). Always begins
  // "I'll ", so the Home shell can fold a project's
  // name into it (see describe).
  final String confirmLine;

  // True when the command works inside a project (the
  // Home shell routes it by opening the most recent
  // project; the editor runs it where it stands).
  final bool needsProject;

  // True when the command runs in place and the Ask
  // sheet stays open to report the outcome (Undo and
  // Redo — there is no other screen to open).
  final bool staysOpen;

  const AskCommand({
    required this.intent,
    required this.name,
    required this.blurb,
    required this.example,
    this.chipLabel,
    required this.phrases,
    required this.confirmLine,
    this.needsProject = true,
    this.staysOpen = false,
  });

  // The sentence shown back before this command runs.
  // With no project name it is the confirm line as
  // written (the editor's wording). With one (the Home
  // shell, where the command first opens that project),
  // the line folds the name in: "I'll open “Beach
  // Trip”, then open Perfect Cuts — …".
  String describe({String? projectName}) {
    // No project to name: the line as written.
    if (projectName == null || !needsProject) return confirmLine;
    // The line minus its "I'll " head, first letter
    // lowered — the tail the folded sentence continues
    // with. The head is matched by position (I, the
    // apostrophe, l, l, space) so the apostrophe's
    // exact shape never matters.
    var tail =
        confirmLine.length > 5 && confirmLine[0] == 'I' && confirmLine[4] == ' '
            ? confirmLine.substring(5)
            : confirmLine;
    if (tail.isNotEmpty) {
      tail = tail[0].toLowerCase() + tail.substring(1);
    }
    return 'I\u2019ll open \u201C$projectName\u201D, then $tail';
  }
}

// Ask's whole command set, in the order the panel
// lists it — which is also the matcher's tie-break
// order (an exact tie goes to the command standing
// first here, so the headline jobs stand early).
const List<AskCommand> askCommands = [
  // Perfect Cuts — the Simone-style ask ("cut the
  // pauses, the repetitions and the mistakes"), routed
  // to the review sheet that lists before it cuts.
  AskCommand(
    intent: AskIntent.perfectCuts,
    name: 'Perfect Cuts',
    blurb: 'Cut pauses, repeated lines and bad takes — '
        'you tick first',
    example: 'Remove the pauses',
    chipLabel: 'Remove pauses & mistakes',
    phrases: [
      'perfect cuts',
      'remove the pauses',
      'remove pauses',
      'cut the pauses',
      'pauses',
      'repeated lines',
      'lines said twice',
      'said it twice',
      'repetitions',
      'retakes',
      'bad takes',
      'mistakes',
      'unfinished tries',
      'tighten the video',
      'tidy the cuts',
    ],
    confirmLine: 'I\u2019ll open Perfect Cuts \u2014 it lists '
        'the pauses, repeated lines and bad takes it '
        'finds, and cuts only the ones you tick.',
  ),
  // Cut Silences — the Audio panel's own list tool.
  AskCommand(
    intent: AskIntent.cutSilences,
    name: 'Cut Silences',
    blurb: 'Find and cut the silent parts — you tick first',
    example: 'Cut the silences',
    chipLabel: 'Cut silences',
    phrases: [
      'cut silences',
      'cut the silences',
      'remove silences',
      'remove the silences',
      'delete silences',
      'trim silences',
      'remove silent parts',
      'silent parts',
      'silences',
    ],
    confirmLine: 'I\u2019ll open the Audio panel \u2014 Cut '
        'Silences stands there. It lists the silent '
        'parts it finds, and cuts only the ones you '
        'tick.',
  ),
  // Auto Captions — the listening sheet that writes
  // the lines.
  AskCommand(
    intent: AskIntent.autoCaptions,
    name: 'Auto Captions',
    blurb: 'Write captions from the speech, on this phone',
    example: 'Add captions',
    chipLabel: 'Add captions',
    phrases: [
      'add captions',
      'make captions',
      'auto captions',
      'generate captions',
      'create captions',
      'write captions',
      'add subtitles',
      'make subtitles',
      'auto subtitles',
    ],
    confirmLine: 'I\u2019ll open Auto Captions \u2014 it '
        'listens to the speech in this project on this '
        'phone and writes the caption lines. You can '
        'fix any word afterwards.',
  ),
  // The Captions panel — the lines that stand, to
  // edit. Its bare "captions" phrase is one word, so
  // "add captions" (two words) still wins for Auto
  // Captions above.
  AskCommand(
    intent: AskIntent.editCaptions,
    name: 'Captions',
    blurb: 'Edit, style or remove the caption lines',
    example: 'Edit the captions',
    phrases: [
      'edit captions',
      'fix captions',
      'change captions',
      'caption style',
      'edit subtitles',
      'fix subtitles',
      'captions',
      'subtitles',
    ],
    confirmLine: 'I\u2019ll open the Captions panel '
        '\u2014 your caption lines stand there to edit, '
        'style or remove.',
  ),
  // Auto SFX — suggested sounds at the good moments.
  AskCommand(
    intent: AskIntent.autoSfx,
    name: 'Auto SFX',
    blurb: 'Suggest sounds at the good moments — '
        'you tick first',
    example: 'Put sounds at the good moments',
    chipLabel: 'Sounds at the good moments',
    phrases: [
      'auto sfx',
      'automatic sound effects',
      'sounds at the good moments',
      'sounds at the best moments',
      'good moments',
      'best moments',
      'put sounds',
      'place the sounds',
      'place sounds for me',
      'add sounds automatically',
    ],
    confirmLine: 'I\u2019ll open Auto SFX \u2014 it '
        'suggests sounds at the good moments and '
        'places only the ones you tick.',
  ),
  // The Sound effects library — browse and place one
  // sound by hand.
  AskCommand(
    intent: AskIntent.sfxLibrary,
    name: 'Sound effects library',
    blurb: 'Browse sound effects and add one at the '
        'playhead',
    example: 'Browse sound effects',
    phrases: [
      'sound effects library',
      'browse sounds',
      'browse sound effects',
      'find a sound',
      'pick a sound',
      'choose a sound',
      'sounds library',
      'library of sounds',
      'sound effects',
    ],
    confirmLine: 'I\u2019ll open the Sound effects '
        'library \u2014 browse the shelves, hear a sound, '
        'and add it at the playhead.',
  ),
  // The Post Generator — the draft post for this
  // video.
  AskCommand(
    intent: AskIntent.postGenerator,
    name: 'Post Generator',
    blurb: 'Draft a post picture, words and hashtags',
    example: 'Make a post for this video',
    chipLabel: 'Make a post',
    phrases: [
      'post generator',
      'make a post',
      'make the post',
      'post for this video',
      'post for the video',
      'social post',
      'title and description',
      'description and hashtags',
      'write a description',
      'post this video',
      'hashtags',
    ],
    confirmLine: 'I\u2019ll open the Post Generator '
        '\u2014 it drafts the post picture, words and '
        'hashtags from this video, ready for you to '
        'edit and save.',
  ),
  // Person Cutout — keep the person, swap the
  // background, on the selected clip.
  AskCommand(
    intent: AskIntent.personCutout,
    name: 'Person Cutout',
    blurb: 'Keep the person, swap the background',
    example: 'Cut out the person',
    chipLabel: 'Cut out the person',
    phrases: [
      'cut out the person',
      'cut the person out',
      'person cutout',
      'remove the background',
      'remove background',
      'change the background',
      'blur the background',
      'background removal',
      'cutout',
    ],
    confirmLine: 'I\u2019ll open Person Cutout \u2014 it '
        'keeps the person in the selected clip and '
        'swaps the background, on this phone. The '
        'result lands as a new clip; the original is '
        'not changed.',
  ),
  // Volume — the Audio panel's slider and fixes.
  AskCommand(
    intent: AskIntent.volume,
    name: 'Volume',
    blurb: 'Volume and sound fixes in the Audio panel',
    example: 'Make it louder',
    chipLabel: 'Make it louder',
    phrases: [
      'make it louder',
      'make the sound louder',
      'raise the volume',
      'increase volume',
      'turn it up',
      'too quiet',
      'sound up',
      'volume',
      'louder',
      'loudness',
    ],
    confirmLine: 'I\u2019ll open the Audio panel \u2014 '
        'the volume slider and the sound fixes stand '
        'there.',
  ),
  // Music — the Audio panel's Add music row. Its bare
  // "music" is one word, so "the music is too quiet"
  // still goes to Volume ("too quiet", two words).
  AskCommand(
    intent: AskIntent.music,
    name: 'Music',
    blurb: 'Add a song or a video\u2019s sound as music',
    example: 'Add music',
    phrases: [
      'add music',
      'background music',
      'add a song',
      'put music',
      'music',
      'song',
    ],
    confirmLine: 'I\u2019ll open the Audio panel \u2014 '
        'Add music stands there: pick a song, or a '
        'video\u2019s sound, for this project.',
  ),
  // Export — the render itself, with the Export
  // panel's settings (the header Export button's own
  // flow).
  AskCommand(
    intent: AskIntent.export,
    name: 'Export',
    blurb: 'Render this video with the Export settings',
    example: 'Export it',
    chipLabel: 'Export the video',
    phrases: [
      'export the video',
      'export it',
      'export',
      'save the video',
      'save my video',
      'download the video',
      'render the video',
      'render',
      'finish the video',
      'make the final video',
    ],
    confirmLine: 'I\u2019ll export this video now, with '
        'the Export panel\u2019s settings \u2014 the '
        'render starts right away and you can watch '
        'it in the Export panel.',
  ),
  // Undo — in place, reported in the sheet.
  AskCommand(
    intent: AskIntent.undo,
    name: 'Undo',
    blurb: 'Take back the last change',
    example: 'Undo that',
    phrases: [
      'undo that',
      'undo it',
      'take that back',
      'take it back',
      'undo',
      'revert',
    ],
    confirmLine: 'I\u2019ll undo the last change.',
    staysOpen: true,
  ),
  // Redo — in place, reported in the sheet.
  AskCommand(
    intent: AskIntent.redo,
    name: 'Redo',
    blurb: 'Put back what Undo took away',
    example: 'Redo that',
    phrases: [
      'redo that',
      'put it back',
      'bring it back',
      'redo',
      'reapply',
    ],
    confirmLine: 'I\u2019ll redo the change Undo took '
        'back.',
    staysOpen: true,
  ),
  // PlayCut — a Home door (needsProject false: it
  // STARTS a project rather than working inside one).
  AskCommand(
    intent: AskIntent.clipper,
    name: 'PlayCut',
    blurb: 'Make a project from a stream link',
    example: 'Clip a video from a link',
    chipLabel: 'Clip from a link',
    phrases: [
      'download from youtube',
      'video from a link',
      'clip from a link',
      'from a link',
      'stream link',
      'fetch a video',
      'youtube',
      'clipper',
      'playcut',
    ],
    confirmLine: 'I\u2019ll open PlayCut \u2014 paste a '
        'stream link and the clip becomes a new '
        'project.',
    needsProject: false,
  ),
  // The Teleprompter — also a Home door.
  AskCommand(
    intent: AskIntent.teleprompter,
    name: 'Teleprompter',
    blurb: 'Record yourself reading a script',
    example: 'Open the teleprompter',
    chipLabel: 'Read a script & record',
    phrases: [
      'teleprompter',
      'prompter',
      'read a script',
      'record myself reading',
      'read while recording',
      'script while i record',
    ],
    confirmLine: 'I\u2019ll open the Teleprompter '
        '\u2014 write a script and record yourself '
        'reading it.',
    needsProject: false,
  ),
];

// Looks a command up by its intent; null when the
// intent names no command (never for the enum's own
// values — every one stands in the set).
AskCommand? askCommandFor(AskIntent intent) {
  for (final command in askCommands) {
    if (command.intent == intent) return command;
  }
  return null;
}

// Splits typed (or pattern) text into word tokens:
// lower-cased, every run of non-word characters a
// separator, empties dropped. Matching over tokens —
// never raw substrings — is what keeps "post" out of
// "postpone" and "cut" out of "cute".
List<String> askTokens(String text) {
  return [
    for (final word in text.toLowerCase().split(RegExp(r'[^a-z0-9]+')))
      if (word.isNotEmpty) word,
  ];
}

// How one phrase scored against the input tokens:
// its word count when its words appear in the input
// IN ORDER (a subsequence — words may stand between
// them, so "edit the captions" finds "edit
// captions"), plus whether they stood TOGETHER (a
// contiguous run), which breaks same-length contests
// toward the phrase the user actually said. Null
// when the phrase does not appear at all.
({int words, bool together})? _phraseScore(
  List<String> phrase,
  List<String> input,
) {
  // An empty phrase never matches.
  if (phrase.isEmpty || input.isEmpty) return null;
  // Walk the input once, taking the phrase's words in
  // order, remembering whether the run ever broke.
  var next = 0;
  var last = -1;
  var together = true;
  for (var i = 0; i < input.length && next < phrase.length; i++) {
    if (input[i] == phrase[next]) {
      if (next > 0 && i != last + 1) together = false;
      last = i;
      next++;
    }
  }
  // The whole phrase must have been found.
  if (next < phrase.length) return null;
  // A one-word phrase is trivially "together".
  if (phrase.length == 1) together = true;
  return (words: phrase.length, together: together);
}

// Matches typed text against the command set and
// answers the winning command, or null when nothing
// in the set fits (the sheet's honest unmatched
// answer). Scoring, in order: the LONGEST matched
// phrase wins (specific beats general — "edit
// captions" over "captions"); a contiguous phrase
// beats a scattered one of the same length; more
// distinct matched phrases beat fewer; a full tie
// goes to the command standing first in the set.
AskCommand? matchAskCommand(
  String text, {
  List<AskCommand> catalogue = askCommands,
}) {
  // The typed words.
  final input = askTokens(text);
  if (input.isEmpty) return null;
  // The standing winner and its score.
  AskCommand? winner;
  var bestWords = 0;
  var bestTogether = false;
  var bestCount = 0;
  for (final command in catalogue) {
    // This command's best phrase, and how many of its
    // phrases matched at all.
    var words = 0;
    var together = false;
    var count = 0;
    for (final phrase in command.phrases) {
      final score = _phraseScore(askTokens(phrase), input);
      if (score == null) continue;
      count++;
      if (score.words > words ||
          (score.words == words && score.together && !together)) {
        words = score.words;
        together = score.together;
      }
    }
    // No phrase matched: this command is out.
    if (count == 0) continue;
    // Strictly better replaces the winner; a tie
    // keeps the earlier command (the catalogue's
    // order is the final word).
    final better = words > bestWords ||
        (words == bestWords && together && !bestTogether) ||
        (words == bestWords && together == bestTogether && count > bestCount);
    if (better) {
      winner = command;
      bestWords = words;
      bestTogether = together;
      bestCount = count;
    }
  }
  return winner;
}
