// sfx_library_sheet.dart — the sound-effects library (wave
// 70): a modal sheet over the Audio panel listing every
// built-in effect by category, with search, preview and Add,
// plus the user's own sounds ("My Sounds").
//
// The sheet is a guest in the editor: everything it needs is
// handed in — the render service, the My Sounds shelf, a
// preview-player factory, the file picker, the media probe,
// the playhead moment, and the onAdd callback that places a
// sound on the project (the editor state's one undo step).
// It owns nothing but its own browsing state, and it stops
// its preview when it closes.
//
// The honesty lines live here, where the user reads them:
// every built-in sound is made by the app itself from tones
// and noise (clean and classic — not recorded real-world
// sounds), and a placed sound is the project's own copy, so
// removing a My Sounds entry can never break a video that
// already uses it.

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../engine/media_probe.dart';
import '../engine/sfx_catalogue.dart';
import '../engine/sfx_preview.dart';
import '../engine/sfx_service.dart';
import '../models/placed_sound.dart';
import '../storage/my_sounds_store.dart';

// One file picked for My Sounds: where it is and the name it
// was picked under (the picker's own facts, like the other
// pick records in the editor).
typedef SfxFilePick = ({String path, String name});

// A length as the library rows speak it: seconds with one
// decimal ("0.7s", "1.5s") — the editor's formatDuration
// short form, kept local so this file never imports the
// editor screen it is a guest of.
String _lengthText(Duration d) =>
    '${(d.inMilliseconds / 1000).toStringAsFixed(1)}s';

// A timeline position as a clock: whole seconds, minutes
// always shown ("0:12", "1:05") — the outcome line's shape.
String _clockText(Duration d) {
  // Whole seconds only: a placement is a moment, not a span.
  final total = d.inSeconds;
  // The minutes and the seconds inside the last minute.
  final minutes = total ~/ 60;
  final seconds = total % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}

// The library sheet. See the header for what is handed in.
class SfxLibrarySheet extends StatefulWidget {
  // Renders built-in effects and makes placed copies.
  final SfxService sfxService;

  // The user's own sounds shelf.
  final MySoundsStore mySoundsStore;

  // Makes the preview player the sheet owns for its lifetime.
  final SfxPreviewPlayer Function() previewPlayerFactory;

  // Picks one audio file for My Sounds (null = cancelled).
  final Future<SfxFilePick?> Function() pickSoundFile;

  // Reads a picked file's facts (its length, that it HAS
  // sound) before it joins My Sounds.
  final MediaProbe probe;

  // The moment Add places sounds at: the editor's playhead,
  // in project export time, read when the sheet opened.
  final Duration playhead;

  // Places one sound on the project (the editor state's
  // addSound: one undo step) and answers the placement as
  // stored, so the outcome line can speak its pinned moment.
  final PlacedSound Function({
    required String path,
    required String name,
    required Duration duration,
  }) onAdd;

  const SfxLibrarySheet({
    super.key,
    required this.sfxService,
    required this.mySoundsStore,
    required this.previewPlayerFactory,
    required this.pickSoundFile,
    required this.probe,
    required this.playhead,
    required this.onAdd,
  });

  @override
  State<SfxLibrarySheet> createState() => _SfxLibrarySheetState();
}

class _SfxLibrarySheetState extends State<SfxLibrarySheet> {
  // The preview player this sheet owns: made on open,
  // stopped and released on close.
  late final SfxPreviewPlayer _player = widget.previewPlayerFactory();

  // The search field's controller (the wave-59 Library
  // pattern: the words live in the sheet and nowhere else).
  final TextEditingController _searchController = TextEditingController();

  // The search words as typed; the lists filter by them.
  String _search = '';

  // The shelf on show: null category and _mine false = All.
  SfxCategory? _category;

  // True when the My Sounds shelf is the one on show.
  bool _mine = false;

  // The My Sounds entries as loaded (null = still loading).
  List<MySoundEntry>? _mySounds;

  // Rendered built-in files by effect id, remembered so a
  // preview toggle knows the file it is playing (and a
  // second preview never re-renders — the service caches
  // too; this map only spares the await).
  final Map<String, String> _renderedPaths = {};

  // The asks in flight (effect ids, 'own', or entry paths):
  // a busy row shows a spinner where its Add button stood,
  // and its buttons rest until the ask lands.
  final Set<String> _busy = {};

  // The outcome line: the last thing that happened, in plain
  // words ("Whoosh added at 0:12."). Errors stand here too,
  // in the theme's error colour (see _error).
  String _status = '';

  // True when [_status] is a failure's real words.
  bool _error = false;

  @override
  void initState() {
    super.initState();
    // Load the My Sounds shelf in the background; the built-in
    // shelves never wait for it.
    unawaited(_loadMine());
  }

  @override
  void dispose() {
    // The preview stops with the sheet, and its player is
    // released (the factory's product is the sheet's own).
    _player.dispose();
    _searchController.dispose();
    super.dispose();
  }

  // Loads (or reloads) the My Sounds shelf into the state.
  Future<void> _loadMine() async {
    try {
      // The shelf as it stands.
      final entries = await widget.mySoundsStore.load();
      if (!mounted) return;
      setState(() => _mySounds = entries);
    } catch (e) {
      // A shelf that cannot be read says so in the status
      // line rather than spinning forever.
      if (!mounted) return;
      setState(() {
        _mySounds = const [];
        _status = 'Could not read My Sounds: $e';
        _error = true;
      });
    }
  }

  // Sets the outcome line (and whether it is an error's words).
  void _say(String text, {bool error = false}) {
    if (!mounted) return;
    setState(() {
      _status = text;
      _error = error;
    });
  }

  // Runs one ask with its busy flag held: the flag lands
  // before the ask and lifts after it, whatever happens.
  Future<void> _withBusy(String key, Future<void> Function() ask) async {
    // Already running (a double tap): the first ask stands.
    if (_busy.contains(key)) return;
    setState(() => _busy.add(key));
    try {
      await ask();
    } finally {
      if (mounted) setState(() => _busy.remove(key));
    }
  }

  // Preview (or stop) one built-in effect: the render comes
  // first — there is nothing to play until the file exists —
  // then the player toggles it.
  Future<void> _toggleBuiltinPreview(SfxEffect effect) async {
    // Already playing this one: stop it.
    final known = _renderedPaths[effect.id];
    if (known != null && _player.playingPath.value == known) {
      await _player.stop();
      return;
    }
    await _withBusy('preview-${effect.id}', () async {
      try {
        // The file (rendered now, or the cached render).
        final path = await widget.sfxService.ensureRendered(effect);
        _renderedPaths[effect.id] = path;
        if (!mounted) return;
        await _player.play(path);
      } catch (e) {
        _say('Could not make ${effect.name}: $e', error: true);
      }
    });
  }

  // Preview (or stop) one of the user's own sounds: the file
  // already stands on the phone, so the toggle is direct.
  Future<void> _toggleMinePreview(MySoundEntry entry) async {
    // Already playing this one: stop it.
    if (_player.playingPath.value == entry.path) {
      await _player.stop();
      return;
    }
    await _player.play(entry.path);
  }

  // Adds one built-in effect to the project at the playhead:
  // render it, copy it for the project, place the copy — the
  // outcome line names the sound and the pinned moment.
  Future<void> _addBuiltin(SfxEffect effect) async {
    await _withBusy('add-${effect.id}', () async {
      try {
        // The render, then the placement's own copy of it.
        final rendered = await widget.sfxService.ensureRendered(effect);
        _renderedPaths[effect.id] = rendered;
        final placedPath = await widget.sfxService.copyForProject(rendered);
        // The placement itself (one undo step, in the state).
        final placed = widget.onAdd(
          path: placedPath,
          name: effect.name,
          duration: effect.duration,
        );
        _say('${placed.name} added at ${_clockText(placed.at)}.');
      } catch (e) {
        _say('Could not add ${effect.name}: $e', error: true);
      }
    });
  }

  // Adds one of the user's own sounds to the project at the
  // playhead: the library copy is copied AGAIN for the
  // project, so the placement never points at the shelf.
  Future<void> _addMine(MySoundEntry entry) async {
    await _withBusy('add-${entry.path}', () async {
      try {
        // The placement's own copy of the shelf's copy.
        final placedPath = await widget.sfxService.copyForProject(entry.path);
        // The placement itself (one undo step, in the state).
        final placed = widget.onAdd(
          path: placedPath,
          name: entry.name,
          duration: entry.duration,
        );
        _say('${placed.name} added at ${_clockText(placed.at)}.');
      } catch (e) {
        _say('Could not add ${entry.name}: $e', error: true);
      }
    });
  }

  // The "Add your own" flow: pick a file, prove it has sound
  // and read its length, then shelve a copy of it. The shelf
  // switches to My Sounds so the user sees where it landed.
  Future<void> _addOwn() async {
    await _withBusy('own', () async {
      // The pick (null = the user changed their mind).
      final pick = await widget.pickSoundFile();
      if (pick == null) return;
      try {
        // The file's facts: it must HAVE sound, and its
        // length is the shelf's record of it.
        final info = await widget.probe.probe(pick.path);
        if (!info.hasAudio) {
          _say('${pick.name} has no sound to add.', error: true);
          return;
        }
        // Shelve the copy and show the shelf it landed on.
        final entries = await widget.mySoundsStore.add(
          pick.path,
          pick.name,
          info.duration,
        );
        if (!mounted) return;
        setState(() {
          _mySounds = entries;
          _mine = true;
          _category = null;
        });
        _say('${pick.name} added to My Sounds.');
      } catch (e) {
        _say('Could not add ${pick.name}: $e', error: true);
      }
    });
  }

  // Removes one My Sounds entry, after a confirm: the dialog
  // says plainly that videos already using the sound keep
  // their own copy — the removal touches the shelf only.
  Future<void> _removeMine(MySoundEntry entry) async {
    // The confirm (false/null = keep it).
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove this sound?'),
        content: Text(
          '“${entry.name}” will be removed from My Sounds. '
          'Videos that already use it keep their own copy.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const ValueKey<String>('sfx-remove-confirm'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _withBusy('remove-${entry.path}', () async {
      try {
        // Stop a preview of the sound being removed.
        if (_player.playingPath.value == entry.path) {
          await _player.stop();
        }
        // The removal itself; the shelf as it now stands.
        final entries = await widget.mySoundsStore.remove(entry.path);
        if (!mounted) return;
        setState(() => _mySounds = entries);
        _say('${entry.name} removed from My Sounds.');
      } catch (e) {
        _say('Could not remove ${entry.name}: $e', error: true);
      }
    });
  }

  // The built-in effects on show: the chosen shelf (or all),
  // filtered by the search words (a name match, folded the
  // wave-59 way — trimmed, case-insensitive).
  List<SfxEffect> get _visibleBuiltins {
    // The shelf's effects.
    final shelf = _category == null
        ? sfxCatalogue
        : sfxInCategory(_category!);
    // The search words, folded.
    final words = _search.trim().toLowerCase();
    if (words.isEmpty) return shelf;
    return [
      for (final effect in shelf)
        if (effect.name.toLowerCase().contains(words)) effect,
    ];
  }

  // The My Sounds entries on show, filtered by the same
  // search words.
  List<MySoundEntry> get _visibleMine {
    // The loaded shelf (empty while it loads).
    final entries = _mySounds ?? const <MySoundEntry>[];
    // The search words, folded.
    final words = _search.trim().toLowerCase();
    if (words.isEmpty) return entries;
    return [
      for (final entry in entries)
        if (entry.name.toLowerCase().contains(words)) entry,
    ];
  }

  @override
  Widget build(BuildContext context) {
    // The sheet's height: nearly the whole screen — a library
    // is browsed, not peeked at.
    final height = MediaQuery.sizeOf(context).height * 0.88;
    return SizedBox(
      // A key so tests can address the sheet directly.
      key: const ValueKey<String>('sfx-library-sheet'),
      height: height,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The header: the library's name and its close.
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
              child: Row(
                children: [
                  // The library's name.
                  const Expanded(
                    child: Text(
                      'Sound effects',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  // Close: back to the Audio panel.
                  IconButton(
                    key: const ValueKey<String>('sfx-close'),
                    icon: const Icon(Icons.close),
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
            // What these sounds are, in one honest line: made
            // by the app itself, from tones and noise — clean
            // and classic, and free to use in any video.
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Every built-in sound is made by the app itself, '
                'from tones and noise — clean and classic, and '
                'free to use in any video. Add puts the sound '
                'at the playhead.',
              ),
            ),
            // The search field (the wave-59 Library pattern):
            // the lists filter as the user types.
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                key: const ValueKey<String>('sfx-search'),
                controller: _searchController,
                onChanged: (value) => setState(() => _search = value),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Search sounds',
                  suffixIcon: _search.isEmpty
                      ? null
                      : IconButton(
                          key: const ValueKey<String>('sfx-search-clear'),
                          icon: const Icon(Icons.clear),
                          tooltip: 'Clear search',
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _search = '');
                          },
                        ),
                ),
              ),
            ),
            // The shelves: All, the four categories, My Sounds.
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  // All built-ins together.
                  ChoiceChip(
                    key: const ValueKey<String>('sfx-chip-all'),
                    label: const Text('All'),
                    selected: !_mine && _category == null,
                    onSelected: (_) => setState(() {
                      _mine = false;
                      _category = null;
                    }),
                  ),
                  const SizedBox(width: 8),
                  // One chip per built-in category.
                  for (final category in SfxCategory.values) ...[
                    ChoiceChip(
                      key: ValueKey<String>('sfx-chip-${category.name}'),
                      label: Text(category.label),
                      selected: !_mine && _category == category,
                      onSelected: (_) => setState(() {
                        _mine = false;
                        _category = category;
                      }),
                    ),
                    const SizedBox(width: 8),
                  ],
                  // The user's own shelf.
                  ChoiceChip(
                    key: const ValueKey<String>('sfx-chip-mine'),
                    label: const Text('My Sounds'),
                    selected: _mine,
                    onSelected: (_) => setState(() => _mine = true),
                  ),
                ],
              ),
            ),
            // Add your own: always standing, whatever shelf is
            // on show — the door into My Sounds.
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: OutlinedButton.icon(
                key: const ValueKey<String>('sfx-add-own'),
                onPressed: _busy.contains('own') ? null : _addOwn,
                icon: const Icon(Icons.add),
                label: const Text('Add your own sound'),
              ),
            ),
            // The list itself, filling what is left.
            Expanded(child: _mine ? _buildMineList() : _buildBuiltinList()),
            // The outcome line: the last thing that happened.
            if (_status.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: Text(
                  _status,
                  key: const ValueKey<String>('sfx-status'),
                  style: TextStyle(
                    color: _error
                        ? Theme.of(context).colorScheme.error
                        : null,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // The built-in list: one row per visible effect — its name
  // and length, a preview button, and its Add button.
  Widget _buildBuiltinList() {
    // The effects on show.
    final effects = _visibleBuiltins;
    // A search that matches nothing says so.
    if (effects.isEmpty) {
      return Center(
        child: Text('No sounds match “${_search.trim()}”.'),
      );
    }
    return ListView.builder(
      itemCount: effects.length,
      itemBuilder: (context, index) {
        // The row's effect.
        final effect = effects[index];
        return _builtinRow(effect);
      },
    );
  }

  // One built-in effect's row.
  Widget _builtinRow(SfxEffect effect) {
    // Whether this row's render/copy ask is in flight.
    final busy = _busy.contains('add-${effect.id}') ||
        _busy.contains('preview-${effect.id}');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      child: Row(
        children: [
          // The name and the length under it.
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  effect.name,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                Text(
                  _lengthText(effect.duration),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          // Preview: play (or stop, while this one plays).
          ValueListenableBuilder<String?>(
            valueListenable: _player.playingPath,
            builder: (context, playing, _) {
              // Whether THIS effect is the one playing (its
              // file must be known — an unrendered effect is
              // never the playing one).
              final isPlaying = playing != null &&
                  playing == _renderedPaths[effect.id];
              return IconButton(
                key: ValueKey<String>('sfx-play-${effect.id}'),
                icon: Icon(isPlaying ? Icons.stop : Icons.play_arrow),
                tooltip: isPlaying ? 'Stop' : 'Play',
                onPressed: busy
                    ? null
                    : () => unawaited(_toggleBuiltinPreview(effect)),
              );
            },
          ),
          // Add: a spinner stands here while the ask runs.
          if (busy)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            TextButton(
              key: ValueKey<String>('sfx-add-${effect.id}'),
              onPressed: () => unawaited(_addBuiltin(effect)),
              child: const Text('Add'),
            ),
        ],
      ),
    );
  }

  // The My Sounds list: the cap line, then one row per entry
  // — name and length, preview, Add, and remove.
  Widget _buildMineList() {
    // Still loading: a quiet spinner, not an empty claim.
    if (_mySounds == null) {
      return const Center(child: CircularProgressIndicator());
    }
    // The entries on show.
    final entries = _visibleMine;
    // One scrolling list for the whole shelf — the cap line
    // first, then the rows — so the view can never overflow
    // the sheet, however short the screen: it scrolls.
    return ListView(
      children: [
        // The shelf's rule, printed: how many it keeps, and
        // that a removal never touches a finished placement.
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            'Your own audio files, copied into the app. '
            'My Sounds keeps up to 24 — the oldest leaves '
            'when a 25th arrives.',
          ),
        ),
        // The rows (or the empty word).
        if (entries.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 48),
            child: Center(
              child: Text(
                _search.trim().isEmpty
                    ? 'No sounds yet. Add your own — any '
                        'audio file on this phone.'
                    : 'No sounds match “${_search.trim()}”.',
              ),
            ),
          )
        else
          for (final entry in entries) _mineRow(entry),
      ],
    );
  }

  // One My Sounds entry's row.
  Widget _mineRow(MySoundEntry entry) {
    // Whether this row's copy ask is in flight.
    final busy = _busy.contains('add-${entry.path}') ||
        _busy.contains('remove-${entry.path}');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      child: Row(
        children: [
          // The name and the length under it.
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                Text(
                  _lengthText(entry.duration),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          // Preview: play (or stop, while this one plays).
          ValueListenableBuilder<String?>(
            valueListenable: _player.playingPath,
            builder: (context, playing, _) {
              // Whether THIS entry is the one playing.
              final isPlaying = playing == entry.path;
              return IconButton(
                key: ValueKey<String>('sfx-play-mine-${entry.path}'),
                icon: Icon(isPlaying ? Icons.stop : Icons.play_arrow),
                tooltip: isPlaying ? 'Stop' : 'Play',
                onPressed: busy
                    ? null
                    : () => unawaited(_toggleMinePreview(entry)),
              );
            },
          ),
          // Add: a spinner stands here while the ask runs.
          if (busy)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else ...[
            TextButton(
              key: ValueKey<String>('sfx-add-mine-${entry.path}'),
              onPressed: () => unawaited(_addMine(entry)),
              child: const Text('Add'),
            ),
            // Remove: off the shelf, after the confirm.
            IconButton(
              key: ValueKey<String>('sfx-remove-mine-${entry.path}'),
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Remove',
              onPressed: () => unawaited(_removeMine(entry)),
            ),
          ],
        ],
      ),
    );
  }
}
