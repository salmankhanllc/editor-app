// brand_widgets.dart — the shared My Brand pieces the panels
// use: the brand colour chips that lead the title colour row
// (video Text panel and photo Text panel alike), the swatch
// circle the chips and the My Brand screen both draw, and the
// "Save this colour to My Brand" flow — the mechanic by which
// the kit GROWS FROM THE WORK (VEED-TEARDOWN.md): a colour the
// user is already using is one tap and a name away from being
// in the kit, inside the very row where colours are chosen.

import 'package:material_ui/material_ui.dart';

import '../storage/brand_store.dart';

// One brand colour swatch: a filled circle in the colour,
// ringed in the accent while it is the chosen one, with a check
// whose colour is picked for contrast (dark on a light swatch,
// white on a dark one) so the mark always reads — the
// BackgroundRow swatch's drawing, shared.
class BrandSwatch extends StatelessWidget {
  const BrandSwatch({
    super.key,
    required this.argb,
    required this.selected,
    this.size = 34,
  });

  // The colour this swatch shows, as an ARGB integer.
  final int argb;

  // True when this swatch is the choice currently in force.
  final bool selected;

  // The circle's diameter in pixels.
  final double size;

  @override
  Widget build(BuildContext context) {
    // The theme accent, used to ring the chosen swatch.
    final scheme = Theme.of(context).colorScheme;
    final accent = scheme.primary;
    // The swatch's colour as a Flutter Color.
    final fill = Color(argb);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: fill,
        shape: BoxShape.circle,
        border: Border.all(
          // The unchosen ring is the ambient ink at low
          // strength, so it reads in both worlds (this widget
          // serves the dark editors and the light Brand screen).
          color: selected
              ? accent
              : scheme.onSurface.withValues(alpha: 0.38),
          width: selected ? 3 : 1,
        ),
      ),
      child: selected
          ? Icon(
              Icons.check,
              size: size * 0.55,
              color: fill.computeLuminance() > 0.6
                  ? Colors.black
                  : Colors.white,
            )
          : null,
    );
  }
}

// The brand colour chips: one chip per kit colour — its swatch
// over its name — in the kit's own order. Shown at the FRONT of
// the title colour row in both editors, before the built-in
// colours, because the kit's colours are the user's own and
// lead every picker they join. Stateless: the chosen colour
// comes in, picks go out.
class BrandColourChips extends StatelessWidget {
  const BrandColourChips({
    super.key,
    required this.colours,
    required this.selectedArgb,
    required this.onPick,
  });

  // The kit's colours, in kit order.
  final List<BrandColour> colours;

  // The ARGB currently in force as a custom colour, or null
  // when a built-in colour is in force (no chip is marked).
  final int? selectedArgb;

  // A chip was tapped: the colour it stands for.
  final ValueChanged<BrandColour> onPick;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 8,
      children: [
        for (final colour in colours)
          InkWell(
            // A key so tests can address one brand chip directly.
            key: ValueKey<String>('brand-chip-${colour.argb}'),
            onTap: () => onPick(colour),
            borderRadius: BorderRadius.circular(8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // The colour itself.
                BrandSwatch(
                  argb: colour.argb,
                  selected: selectedArgb == colour.argb,
                ),
                const SizedBox(height: 2),
                // Its name, small under the swatch — the caption
                // that says whose colour this is.
                SizedBox(
                  width: 56,
                  child: Text(
                    colour.name,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// The "Save this colour to My Brand" flow, shared by both Text
// panels: a small dialog asks for the colour's name (prefilled
// with the colour's own name — the built-in's label, so the
// common case is one tap), the colour joins the kit, and the
// outcome is spoken in a SnackBar: saved, already there, or the
// kit is full. [onSaved] runs after a save lands so the caller
// can refresh the kit its panel is showing.
Future<void> saveColourToBrand({
  required BuildContext context,
  required BrandStore store,
  required String colourName,
  required int argb,
  required VoidCallback onSaved,
}) async {
  // Ask for the name first (null = the user backed out).
  final name = await showDialog<String>(
    context: context,
    builder: (_) => _BrandColourNameDialog(initialName: colourName),
  );
  // Backed out, or the panel is gone: nothing to save.
  if (name == null || !context.mounted) return;
  // The kit before the save, to tell "saved" from "already
  // there" and "full" afterwards.
  final before = await store.load();
  // Save (the store dedupes by value and enforces the cap).
  final after = await store.addColour(BrandColour(name: name, argb: argb));
  // The panel may have closed while the store worked.
  if (!context.mounted) return;
  // Refresh the caller's kit either way (a delete elsewhere may
  // have landed in between).
  onSaved();
  // Speak the outcome, in plain words.
  final String message;
  if (after.colours.length > before.colours.length) {
    message = 'Saved to My Brand';
  } else if (before.colours.any((entry) => entry.argb == argb)) {
    message = 'That colour is already in My Brand';
  } else {
    message = 'My Brand is full — remove a colour first';
  }
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message)),
  );
}

// The name dialog for saving a colour to the kit: one field,
// prefilled, with Cancel and Save. Answers the trimmed name, or
// null when cancelled (or when the name is blank — Save sleeps
// then, so null only ever means "backed out").
class _BrandColourNameDialog extends StatefulWidget {
  const _BrandColourNameDialog({required this.initialName});

  // The name the field starts with (the colour's own name).
  final String initialName;

  @override
  State<_BrandColourNameDialog> createState() =>
      _BrandColourNameDialogState();
}

class _BrandColourNameDialogState extends State<_BrandColourNameDialog> {
  // The field's controller, born with the colour's name in it.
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
      title: const Text('Save to My Brand'),
      content: TextField(
        // A key so tests can type the name.
        key: const ValueKey<String>('brand-colour-name-field'),
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(labelText: 'Colour name'),
        // Typing rebuilds so Save wakes as soon as a name exists.
        onChanged: (_) => setState(() {}),
      ),
      actions: [
        // Back out: the safe default, listed first.
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          // A key so tests can press the very button.
          key: const ValueKey<String>('brand-colour-name-save'),
          // A blank name cannot be saved.
          onPressed: _controller.text.trim().isEmpty
              ? null
              : () => Navigator.of(context).pop(_controller.text.trim()),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
