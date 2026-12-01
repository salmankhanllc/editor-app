// background_row.dart — the Background choice row, shared by the
// video editor's Size panel and the photo editor's Size panel:
// what fills the canvas space a clip or photo does not cover when
// its shape differs from the chosen canvas shape (the model is
// models/background_settings.dart; the builders do the filling).
//
// The row is the choice only — a "Background" label, the three
// fills as segmented buttons (Black / Blur / Colour), and, while
// Colour is chosen, the swatch row. Each panel adds its own
// plain-words line under the row saying what the chosen fill does
// (the words differ: a video's black fill is bars around a fitted
// clip, a photo's black fill is the crop-to-fill).

import 'package:material_ui/material_ui.dart';

import '../models/background_settings.dart';
import '../storage/brand_store.dart';
import 'brand_widgets.dart';

/// The Background chooser: segmented fill buttons plus the colour
/// swatches. Stateless — the current choice comes in, changes go
/// out through [onChanged] as a whole new BackgroundSettings.
class BackgroundRow extends StatelessWidget {
  const BackgroundRow({
    super.key,
    required this.background,
    required this.onChanged,
    this.brandColours = const [],
  });

  // The choice currently stored (on the project / the photo edit).
  final BackgroundSettings background;

  // A fill or swatch was tapped: the new choice, whole.
  final ValueChanged<BackgroundSettings> onChanged;

  // The user's My Brand colours, joining the swatch row AFTER
  // the built-ins (the kit grows the row; it does not replace
  // it). Empty — the default, and what a caller with no kit
  // loaded passes — leaves the row exactly as it has always
  // been. Picking one stores its ARGB as the settings' custom
  // colour (models/background_settings.dart).
  final List<BrandColour> brandColours;

  @override
  Widget build(BuildContext context) {
    // The theme accent, used to outline the chosen swatch.
    final accent = Theme.of(context).colorScheme.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The row's label, in the panels' group-label style.
        const Text(
          'Background',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        // The three fills, labelled the way beginners say them.
        SegmentedButton<BackgroundFill>(
          segments: const [
            ButtonSegment(value: BackgroundFill.black, label: Text('Black')),
            ButtonSegment(value: BackgroundFill.blur, label: Text('Blur')),
            ButtonSegment(
                value: BackgroundFill.colour, label: Text('Colour')),
          ],
          selected: {background.fill},
          onSelectionChanged: (s) =>
              onChanged(background.copyWith(fill: s.first)),
        ),
        // The swatches, only while the Colour fill is chosen:
        // the built-ins first, then the My Brand colours (a Wrap
        // now, so a full kit can never push the row off the
        // panel's edge).
        if (background.fill == BackgroundFill.colour) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final colour in BackgroundColour.values)
                _swatch(colour, accent),
              for (final colour in brandColours) _brandSwatch(colour),
            ],
          ),
        ],
      ],
    );
  }

  // One colour swatch: a filled circle in the colour, outlined in
  // the accent while it is the chosen one, carrying a check mark
  // whose colour is picked for contrast (dark on a light swatch,
  // white on a dark one) so the mark always reads.
  Widget _swatch(BackgroundColour colour, Color accent) {
    // True when this swatch is the stored colour — only while no
    // custom brand colour is in force (a brand colour in force
    // means NO built-in is the choice, whatever the stored
    // swatch still says).
    final isSelected =
        background.customArgb == null && background.colour == colour;
    // The swatch's colour as a Flutter Color.
    final fill = Color(colour.argb);
    return InkWell(
      onTap: () => onChanged(
        background.copyWith(colour: colour, clearCustomArgb: true),
      ),
      customBorder: const CircleBorder(),
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: fill,
          shape: BoxShape.circle,
          border: Border.all(
            color: isSelected ? accent : Colors.white38,
            width: isSelected ? 3 : 1,
          ),
        ),
        child: isSelected
            ? Icon(
                Icons.check,
                size: 18,
                color: fill.computeLuminance() > 0.6
                    ? Colors.black
                    : Colors.white,
              )
            : null,
      ),
    );
  }

  // One My Brand swatch: the shared brand swatch drawing, with
  // the colour's name as its tooltip. Picking it chooses the
  // Colour fill with this colour as the custom colour.
  Widget _brandSwatch(BrandColour colour) {
    return Tooltip(
      message: colour.name,
      child: InkWell(
        // A key so tests can address one brand swatch directly.
        key: ValueKey<String>('background-brand-${colour.argb}'),
        onTap: () => onChanged(background.copyWith(
          fill: BackgroundFill.colour,
          customArgb: colour.argb,
        )),
        customBorder: const CircleBorder(),
        child: BrandSwatch(
          argb: colour.argb,
          selected: background.customArgb == colour.argb,
        ),
      ),
    );
  }
}
