// brand_screen.dart — the My Brand screen: the one door to the
// user's brand kit (storage/brand_store.dart).
//
// Three shelves, each with its real controls and nothing else:
//   * COLOURS — the kit's colours as a list (swatch, name,
//     delete), plus "Add a colour": a name and a pick from the
//     app's own colours (the title colours, the background
//     colours and the accent colours — no hex entry; a colour
//     you can name is a colour you can find again). The cap is
//     printed on the shelf, and Add sleeps at the cap.
//   * LOGO — the kit's one logo file: its picture (or "No logo
//     yet"), and Set / Change / Remove. Setting copies the
//     picked image into the app's own storage (storage/
//     logo_store.dart) — the kit never points at the picker's
//     cache. Where the logo LANDS on a video is the video's own
//     choice (the Sticker panel's My logo section), not this
//     screen's: this screen owns the kit, the panels own the
//     placing.
//   * MY TITLE STYLE — the six Title Style recipes as tiles;
//     the chosen one seeds NEW projects' titles. The small
//     print under the shelf says exactly that, including the
//     half that protects old work: projects you already have
//     keep theirs.
//
// The screen is reached from Settings (About & legal) and from
// the Me tab — the two doors the kit's pieces are used near.

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../engine/title_png.dart';
import '../models/background_settings.dart';
import '../models/title_settings.dart';
import '../models/title_style_preset.dart';
import '../settings/editor_defaults.dart';
import '../storage/brand_store.dart';
import '../storage/logo_store.dart';
import 'brand_widgets.dart';

class BrandScreen extends StatefulWidget {
  const BrandScreen({
    super.key,
    required this.brandStore,
    this.logoStore,
    this.logoPicker,
  });

  // The kit store this screen reads and writes.
  final BrandStore brandStore;

  // Optional logo importer (copies a picked image into the
  // app's own storage). Null = the real app-storage importer.
  final LogoStore? logoStore;

  // Optional logo picker seam: answers the picked image's
  // (path, display name), or null when the user cancels. Tests
  // answer a prepared file; null = the real file picker,
  // images only.
  final Future<(String, String)?> Function()? logoPicker;

  @override
  State<BrandScreen> createState() => _BrandScreenState();
}

class _BrandScreenState extends State<BrandScreen> {
  // The logo importer: the one handed in, or the real one.
  late final LogoStore _logoStore = widget.logoStore ?? AppLogoStore();

  // The kit as loaded (and as every change here re-saves it).
  // Starts empty so the shelves can paint before the read lands.
  BrandKit _kit = BrandKit.empty;

  @override
  void initState() {
    super.initState();
    // Load the kit (fire-and-forget: the shelves fill in when
    // the answer lands).
    _reload();
  }

  // Reads the kit back from the store into the screen's state.
  Future<void> _reload() async {
    // The kit as stored.
    final kit = await widget.brandStore.load();
    if (!mounted) return;
    setState(() => _kit = kit);
  }

  // Speaks a plain outcome line (the panels' SnackBar habit).
  void _say(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  // The Add-a-colour flow: the dialog gathers a name and a
  // colour; the store adds it (or refuses — a duplicate value,
  // or the cap — and the refusal is spoken plainly).
  Future<void> _addColour() async {
    // The dialog's answer (null = backed out).
    final colour = await showDialog<BrandColour>(
      context: context,
      builder: (_) => const _AddBrandColourDialog(),
    );
    if (colour == null || !mounted) return;
    // The kit before, to tell "added" from a refusal after.
    final before = _kit;
    // Add it (the store dedupes by value and enforces the cap).
    final after = await widget.brandStore.addColour(colour);
    if (!mounted) return;
    setState(() => _kit = after);
    // Speak the outcome, in plain words.
    if (after.colours.length > before.colours.length) {
      _say('Added to My Brand');
    } else if (before.colours.any((entry) => entry.argb == colour.argb)) {
      _say('That colour is already in My Brand');
    } else {
      _say('My Brand is full — remove a colour first');
    }
  }

  // Deletes one colour from the kit, behind a confirm dialog
  // that says what a delete does NOT touch (projects keep the
  // colours they already use — a title that picked this colour
  // keeps its value; only the kit's shelf loses the entry).
  Future<void> _deleteColour(BrandColour colour) async {
    // The dialog's answer (true = delete).
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Remove ${colour.name}?'),
        content: const Text(
          'The colour leaves My Brand. Videos and photos that '
          'already use it keep it — only the shelf loses it.',
        ),
        actions: [
          // Keep it: the safe default, listed first.
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          // Remove: in red, because it cannot be undone.
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    // Remove it and show the shelf as it now stands.
    final after = await widget.brandStore.removeColour(colour);
    if (!mounted) return;
    setState(() => _kit = after);
  }

  // The Set/Change logo flow: pick an image, copy it into the
  // app's own storage, and point the kit at the copy. A failure
  // shows its real reason (the house rule), never a generic
  // "failed".
  Future<void> _pickLogo() async {
    try {
      // The picked image (path + display name), from the seam
      // or the real picker.
      final picked = await (widget.logoPicker?.call() ?? _pickLogoFile());
      // The user cancelled: nothing to do.
      if (picked == null || !mounted) return;
      // Copy it into the app's own storage; the kit keeps the
      // STORED path, never the picker's.
      final storedPath = await _logoStore.importLogo(picked.$1, picked.$2);
      // Point the kit at the copy and show the shelf anew.
      final after = await widget.brandStore.setLogoPath(storedPath);
      if (!mounted) return;
      setState(() => _kit = after);
    } catch (e) {
      // The pick or the copy failed: the real reason, plainly.
      if (!mounted) return;
      _say('Could not set the logo: $e');
    }
  }

  // The real logo picker: one image file, answered as its
  // (path, display name) — or null when the user cancels or the
  // platform hands back no path.
  Future<(String, String)?> _pickLogoFile() async {
    // file_picker, images only, single pick.
    final files = await FilePicker.pickFiles(type: FileType.image);
    if (files.isEmpty) return null;
    // The one chosen file (null path = nothing usable came back).
    final file = files.first;
    if (file.path == null) return null;
    return (file.path!, file.name);
  }

  // Removes the kit's logo: the kit forgets the path. (The
  // stored copy stays in the app's storage, unreferenced —
  // setting a logo again is the way back, and no project loses
  // anything: a project whose logo file is not in the kit
  // simply exports without one.)
  Future<void> _removeLogo() async {
    // Clear the path and show the shelf as it now stands.
    final after = await widget.brandStore.setLogoPath(null);
    if (!mounted) return;
    setState(() => _kit = after);
  }

  // Chooses (or, with null, clears) the kit's title style: the
  // recipe NEW projects start with from now on.
  Future<void> _chooseTitleStyle(String? id) async {
    // Save the choice and show the shelf as it now stands.
    final after = await widget.brandStore.setTitleStyleId(id);
    if (!mounted) return;
    setState(() => _kit = after);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('My Brand')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ---- Colours ----
          _sectionHeader('Colours'),
          // The cap, printed on the shelf (the store enforces
          // the same number — see brand_store.dart).
          Text(
            'Up to ${BrandStore.maxColours} colours are kept. '
            'Your colours lead the colour rows in the Text and '
            'Background choices.',
            style: const TextStyle(fontSize: 14, color: Colors.grey),
          ),
          const SizedBox(height: 12),
          // The empty shelf says so plainly.
          if (_kit.colours.isEmpty)
            const Text(
              'No colours yet. Add one below, or save a colour '
              'from the title colour row while you edit.',
              style: TextStyle(fontSize: 16),
            ),
          // One row per colour: swatch, name, delete.
          for (final colour in _kit.colours)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: BrandSwatch(argb: colour.argb, selected: false),
              title: Text(colour.name, style: const TextStyle(fontSize: 17)),
              trailing: IconButton(
                // A key so tests can delete one colour directly.
                key: ValueKey<String>('brand-delete-colour-${colour.argb}'),
                icon: const Icon(Icons.delete_outline),
                tooltip: 'Remove ${colour.name}',
                onPressed: () => _deleteColour(colour),
              ),
            ),
          const SizedBox(height: 8),
          // Add a colour — sleeps at the cap (the line above the
          // shelf already said why).
          SizedBox(
            width: double.infinity,
            height: 56,
            child: OutlinedButton.icon(
              // A key so tests can open the dialog directly.
              key: const ValueKey<String>('brand-add-colour'),
              onPressed: _kit.colours.length >= BrandStore.maxColours
                  ? null
                  : _addColour,
              icon: const Icon(Icons.add, size: 28),
              label: const Text(
                'Add a colour',
                style: TextStyle(fontSize: 20),
              ),
            ),
          ),
          const SizedBox(height: 24),
          // ---- Logo ----
          _sectionHeader('Logo'),
          _buildLogoSection(),
          const SizedBox(height: 24),
          // ---- My title style ----
          _sectionHeader('My title style'),
          // The tiles: the six recipes, each rendered by the
          // title PNG renderer, the chosen one marked — plus a
          // plain "No style" tile that clears the choice.
          _BrandTitleStyleTiles(
            selectedId: _kit.titleStyleId,
            onSelected: _chooseTitleStyle,
          ),
          const SizedBox(height: 8),
          // The scope, said in print where the choice is made:
          // new projects only — existing work is never rewritten
          // by a kit change.
          const Text(
            'New projects start with this title style. Projects '
            'you already have keep theirs.',
            style: TextStyle(fontSize: 14, color: Colors.grey),
          ),
        ],
      ),
    );
  }

  // A section's title, in the app's title style (the Settings
  // screen's shape).
  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(title, style: Theme.of(context).textTheme.titleLarge),
    );
  }

  // The Logo section's body: the current logo's picture with
  // Change / Remove, or the "No logo yet" line with Set logo.
  Widget _buildLogoSection() {
    // The kit's logo path, when one is set.
    final logoPath = _kit.logoPath;
    if (logoPath == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // The empty state, plainly.
          const Text('No logo yet', style: TextStyle(fontSize: 16)),
          const SizedBox(height: 4),
          // What a logo is for, in one line.
          const Text(
            'Your logo can sit in a corner of every video — '
            'place it from the Sticker tool while you edit.',
            style: TextStyle(fontSize: 14, color: Colors.grey),
          ),
          const SizedBox(height: 12),
          // Set logo: the picker + import flow.
          SizedBox(
            width: double.infinity,
            height: 56,
            child: OutlinedButton.icon(
              // A key so tests can press the very button.
              key: const ValueKey<String>('brand-set-logo'),
              onPressed: _pickLogo,
              icon: const Icon(Icons.image, size: 28),
              label: const Text(
                'Set logo',
                style: TextStyle(fontSize: 20),
              ),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The logo itself, shown at a modest height on a DARK
        // stage (logos are often transparent — the stage keeps
        // a white logo visible). The stage stays dark in both
        // worlds on purpose, like the editors' preview stage:
        // it is a picture surface, not page furniture (wave
        // 28). A file that will not decode shows an icon
        // instead of breaking the screen.
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF1C1C1E),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Image.file(
            File(logoPath),
            height: 96,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const Icon(
              Icons.broken_image_outlined,
              size: 48,
            ),
          ),
        ),
        const SizedBox(height: 12),
        // Change / Remove, side by side.
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 56,
                child: OutlinedButton.icon(
                  // A key so tests can press the very button.
                  key: const ValueKey<String>('brand-change-logo'),
                  onPressed: _pickLogo,
                  icon: const Icon(Icons.image, size: 26),
                  label: const Text(
                    'Change',
                    style: TextStyle(fontSize: 18),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 56,
                child: OutlinedButton.icon(
                  // A key so tests can press the very button.
                  key: const ValueKey<String>('brand-remove-logo'),
                  onPressed: _removeLogo,
                  icon: const Icon(Icons.delete_outline, size: 26),
                  label: const Text(
                    'Remove',
                    style: TextStyle(fontSize: 18),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// One candidate colour for the Add-a-colour dialog: a name and
// an ARGB, gathered from the app's own colour sets.
class _ColourCandidate {
  // The colour's name (the set it came from named it).
  final String name;

  // The colour as an ARGB integer.
  final int argb;

  const _ColourCandidate(this.name, this.argb);
}

// Every colour the Add dialog offers: the title colours, the
// background colours and the theme's accent colours, deduped by
// value (the first name wins — the title set names its colours
// the way the panels say them). No hex entry: a colour you can
// name is a colour you can find again.
List<_ColourCandidate> _colourCandidates() {
  // The candidates, in set order, one per distinct value.
  final candidates = <_ColourCandidate>[];
  // Adds one colour unless its value is already offered.
  void add(String name, int argb) {
    if (candidates.any((entry) => entry.argb == argb)) return;
    candidates.add(_ColourCandidate(name, argb));
  }

  // The title colours (the panels' own names).
  for (final colour in TitleColor.values) {
    add(colour.label, colour.argb);
  }
  // The background colours.
  for (final colour in BackgroundColour.values) {
    add(colour.label, colour.argb);
  }
  // The accent colours (Settings → Appearance's set).
  for (final option in accentOptions) {
    add(option.name, option.argb);
  }
  return candidates;
}

// The Add-a-colour dialog: a name field and a grid of the app's
// own colours to pick from. Picking a colour fills the name
// field with the colour's name (the user may rename it before
// saving — the kit stores the name they leave). Answers the
// chosen BrandColour, or null when backed out.
class _AddBrandColourDialog extends StatefulWidget {
  const _AddBrandColourDialog();

  @override
  State<_AddBrandColourDialog> createState() => _AddBrandColourDialogState();
}

class _AddBrandColourDialogState extends State<_AddBrandColourDialog> {
  // The candidates, gathered once (the app's colour sets).
  final List<_ColourCandidate> _candidates = _colourCandidates();

  // The field's controller (the picked colour's name, editable).
  final TextEditingController _nameController = TextEditingController();

  // The picked candidate's ARGB (null = nothing picked yet).
  int? _pickedArgb;

  @override
  void dispose() {
    // The dialog is fully gone when this runs — safe to dispose.
    _nameController.dispose();
    super.dispose();
  }

  // Picks one candidate: the swatch marks, and the name field
  // takes the colour's name (still editable afterwards).
  void _pick(_ColourCandidate candidate) {
    setState(() {
      _pickedArgb = candidate.argb;
      _nameController.text = candidate.name;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add a colour'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The name field (filled by a pick, editable).
            TextField(
              // A key so tests can type the name.
              key: const ValueKey<String>('brand-new-colour-name'),
              controller: _nameController,
              decoration: const InputDecoration(labelText: 'Colour name'),
              // Typing rebuilds so Add wakes with the form.
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),
            // The pick grid: one swatch per candidate colour,
            // the picked one ringed.
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final candidate in _candidates)
                  Tooltip(
                    message: candidate.name,
                    child: InkWell(
                      // A key so tests can pick one colour.
                      key: ValueKey<String>(
                          'brand-candidate-${candidate.argb}'),
                      onTap: () => _pick(candidate),
                      customBorder: const CircleBorder(),
                      child: BrandSwatch(
                        argb: candidate.argb,
                        selected: _pickedArgb == candidate.argb,
                        size: 40,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        // Back out: the safe default, listed first.
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          // A key so tests can press the very button.
          key: const ValueKey<String>('brand-new-colour-save'),
          // Needs both halves: a picked colour and a name.
          onPressed: _pickedArgb == null || _nameController.text.trim().isEmpty
              ? null
              : () => Navigator.of(context).pop(
                    BrandColour(
                      name: _nameController.text.trim(),
                      argb: _pickedArgb!,
                    ),
                  ),
          child: const Text('Add'),
        ),
      ],
    );
  }
}

// The My title style tiles: the six Title Style recipes, each
// showing the word "Title" rendered by the title PNG renderer
// with that recipe on (the Text panel tiles' pattern), the
// chosen one marked — a style IS a state here, unlike in the
// Text panel where a recipe is an action — plus a "No style"
// tile that clears the choice. Tapping answers the recipe's id
// (or null for No style) through [onSelected].
class _BrandTitleStyleTiles extends StatefulWidget {
  const _BrandTitleStyleTiles({
    required this.selectedId,
    required this.onSelected,
  });

  // The chosen recipe's id (null = no style chosen).
  final String? selectedId;

  // A tile was tapped: the recipe's id, or null for No style.
  final ValueChanged<String?> onSelected;

  @override
  State<_BrandTitleStyleTiles> createState() => _BrandTitleStyleTilesState();
}

class _BrandTitleStyleTilesState extends State<_BrandTitleStyleTiles> {
  // The PNG renderer the export itself uses.
  final TitlePngRenderer _renderer = TitlePngRenderer();

  // The rendered sample PNG path per recipe id (absent = still
  // rendering, or the render failed and the text stand-in stays).
  final Map<String, String> _paths = {};

  @override
  void initState() {
    super.initState();
    // Render the one round of samples right away.
    _render();
  }

  // Renders one sample per recipe at a small width, each into
  // its own temp file, swapping them in as they land (the Text
  // panel tiles' flow, unchanged).
  void _render() {
    for (final preset in titleStylePresets) {
      _renderer
          .render(
        settings: preset.applyTo(const TitleSettings(text: 'Title')),
        exportWidth: 360,
        // One file per recipe, named for its id.
        outputPath: '${Directory.systemTemp.path}'
            '/editor_brand_preset_${preset.id}.png',
      )
          .then((path) {
        // A disposed screen makes this stale.
        if (!mounted) return;
        setState(() => _paths[preset.id] = path);
      }).catchError((Object _) {
        // A failed sample just leaves the text stand-in in place.
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Three tiles to a row, the Text panel tiles' grid shape.
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
        childAspectRatio: 1.7,
      ),
      // The six recipes plus the No style tile, first.
      itemCount: titleStylePresets.length + 1,
      itemBuilder: (context, index) {
        // The first tile clears the choice.
        if (index == 0) return _noStyleTile();
        return _tile(titleStylePresets[index - 1]);
      },
    );
  }

  // The No style tile: chosen while no recipe is the kit's —
  // new projects then start with the plain default title.
  Widget _noStyleTile() {
    // The theme accent, used to mark the chosen tile.
    final scheme = Theme.of(context).colorScheme;
    final accent = scheme.primary;
    // True while no recipe is chosen.
    final isSelected = widget.selectedId == null;
    return InkWell(
      // A key so tests can address the tile directly.
      key: const ValueKey<String>('brand-style-none'),
      onTap: () => widget.onSelected(null),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          // Unchosen tiles take the ink at a whisper; the ring
          // likewise (this screen lives in the light shell).
          color: isSelected
              ? accent.withValues(alpha: 0.25)
              : scheme.onSurface.withValues(alpha: 0.05),
          border: Border.all(
            color: isSelected
                ? accent
                : scheme.onSurface.withValues(alpha: 0.16),
            width: isSelected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // The stand-in sample: the plain word.
            Text('Title', style: TextStyle(fontWeight: FontWeight.bold)),
            SizedBox(height: 4),
            // The tile's name.
            Text('No style', style: TextStyle(fontSize: 11)),
          ],
        ),
      ),
    );
  }

  // One recipe's tile: its rendered sample (or the text
  // stand-in) over the recipe's name, marked while it is the
  // kit's chosen style.
  Widget _tile(TitleStylePreset preset) {
    // The theme accent, used to mark the chosen tile.
    final scheme = Theme.of(context).colorScheme;
    final accent = scheme.primary;
    // True while this recipe is the kit's chosen style.
    final isSelected = widget.selectedId == preset.id;
    // This recipe's rendered sample, when it has landed.
    final path = _paths[preset.id];
    return InkWell(
      // A key so tests can address one recipe's tile directly.
      key: ValueKey<String>('brand-style-${preset.id}'),
      onTap: () => widget.onSelected(preset.id),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: isSelected
              ? accent.withValues(alpha: 0.25)
              : scheme.onSurface.withValues(alpha: 0.05),
          border: Border.all(
            color: isSelected
                ? accent
                : scheme.onSurface.withValues(alpha: 0.16),
            width: isSelected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          children: [
            // The sample picture, in a slot that takes whatever
            // height the tile leaves it (the Text panel tiles'
            // overflow guard).
            Expanded(
              child: path == null
                  ? Center(
                      child: Text(
                        preset.allCaps ? 'TITLE' : 'Title',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Color(preset.color.argb),
                        ),
                      ),
                    )
                  : Image.file(
                      File(path),
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => Center(
                        child: Text(
                          preset.allCaps ? 'TITLE' : 'Title',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Color(preset.color.argb),
                          ),
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 4),
            // The recipe's name under its sample.
            Text(
              preset.name,
              style: const TextStyle(fontSize: 11),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}
