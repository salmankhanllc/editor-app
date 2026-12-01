// design_widgets.dart — the shared building blocks of the
// wave-28 design language (CapCut's grammar, Edits' minimal
// cleanliness — see app_theme.dart).
//
// Screens compose these widgets instead of hand-drawing the
// same card, section label, settings row, tool button and home
// action card again in every file. Their behaviour is purely
// presentational: callers keep ownership of keys, callbacks,
// labels and state. Their colours are THEME-DRIVEN, so the
// same widget reads correctly in both worlds: a PanelCard is a
// white card in the light shell and a #1C1C1E panel in the
// dark editor, because each world supplies its own theme.

import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';

// A small section label in the design system's muted, spaced
// label style. The caller's words are preserved exactly; the
// visual treatment supplies the professional hierarchy.
class SectionLabel extends StatelessWidget {
  // Creates a section label with optional space underneath.
  const SectionLabel(this.text, {super.key, this.bottomPadding = 10});

  // The exact words the caller wants shown.
  final String text;

  // Space between the label and the group it introduces.
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    // The shared label style, made quieter and more widely
    // tracked than body text so it reads as structure. The
    // muted tone comes from the ambient theme, so the label
    // reads in both worlds.
    final style = Theme.of(context).textTheme.labelMedium?.copyWith(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 1.15,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        );
    return Padding(
      padding: EdgeInsets.only(bottom: bottomPadding),
      child: Text(text, style: style),
    );
  }
}

// A standard grouped surface: the ambient theme's surface
// fill, a hairline edge and the design system's 24-pixel
// corner — white in the shell, #1C1C1E in the editor.
class PanelCard extends StatelessWidget {
  // Creates a panel card around one child.
  const PanelCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.card),
    this.margin,
    this.radius = AppSpacing.cardRadius,
  });

  // The content placed inside the card.
  final Widget child;

  // The content padding inside the surface.
  final EdgeInsetsGeometry padding;

  // Optional outside spacing chosen by the screen.
  final EdgeInsetsGeometry? margin;

  // The card's corner radius.
  final double radius;

  @override
  Widget build(BuildContext context) {
    // A real Card (its own Material) rather than a decorated
    // Container: ListTiles inside a PanelCard must find the
    // card's Material as their nearest Material ancestor, or
    // the framework asserts their ink would be hidden. Fill
    // and hairline come from the ambient theme's scheme, so
    // the card belongs to whichever world hosts it.
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: margin ?? EdgeInsets.zero,
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(color: scheme.outline),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

// One professional settings/list row: a 38-pixel icon tile, a
// title, an optional subtitle and a caller-owned trailing
// control or value. It remains a ListTile underneath so the
// app's existing row finders and accessibility behaviour stay
// familiar.
class SettingsRow extends StatelessWidget {
  // Creates a settings row.
  const SettingsRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.iconColor,
    this.titleColor,
    this.enabled = true,
  });

  // The row's icon.
  final IconData icon;

  // The row's exact title.
  final String title;

  // The row's optional explanatory line.
  final String? subtitle;

  // A caller-owned value, switch, button or chevron.
  final Widget? trailing;

  // The row tap action, when it has one.
  final VoidCallback? onTap;

  // Optional icon colour override, used for destructive rows.
  final Color? iconColor;

  // Optional title colour override, used for destructive rows.
  final Color? titleColor;

  // Whether the row should read as enabled.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    // The ambient theme drives the row: the accent tints
    // ordinary row icons, the icon tile is the theme's raised
    // container tone (soft grey in the shell, #26262B in the
    // editor), and text takes the theme's surface colours.
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = scheme.primary;
    // A tapped row with no explicit trailing widget gets the
    // standard forward chevron; data rows keep their own value.
    final effectiveTrailing = trailing ??
        (onTap == null
            ? null
            : Icon(Icons.chevron_right, color: scheme.onSurfaceVariant));
    return ListTile(
      enabled: enabled,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          icon,
          size: 20,
          color: enabled ? (iconColor ?? accent) : scheme.onSurfaceVariant,
        ),
      ),
      title: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
              fontSize: 15,
              color: titleColor ?? scheme.onSurface,
            ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
      trailing: effectiveTrailing,
      onTap: onTap,
    );
  }
}

// One editor tool-line button: a 54-wide slot holding a
// 24-pixel icon, with its label directly underneath. The open
// tool is marked by accent TINT alone — icon and label take
// the accent, with no plate or border behind them (the
// wave-28 design's Edits-style minimalism); disabled tools
// fade without changing layout.
class ToolButton extends StatelessWidget {
  // Creates one tool button for either editor's tool line.
  const ToolButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.selected = false,
    this.width = 72,
  });

  // The icon widget supplied by the editor.
  final Widget icon;

  // The tool's exact visible label.
  final String label;

  // The tap action, or null while the tool is disabled.
  final VoidCallback? onPressed;

  // Whether this tool's panel is currently open.
  final bool selected;

  // The fixed slot width in the horizontal tool line.
  final double width;

  @override
  Widget build(BuildContext context) {
    // The theme's accent marks the open tool (the design cyan
    // in the editor, whose theme fixes it).
    final scheme = Theme.of(context).colorScheme;
    final accent = scheme.primary;
    // Disabled tools use muted artwork but retain their slot.
    final foreground = selected
        ? accent
        : (onPressed == null ? scheme.onSurfaceVariant : scheme.onSurface);
    return SizedBox(
      width: width,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: foreground,
          padding: EdgeInsets.zero,
          minimumSize: Size(width, 68),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // The fixed visual slot: 54 wide, 38 high. It keeps
            // its box so the line's rhythm never changes, but
            // paints nothing — selection is tint, not a plate.
            Container(
              width: 54,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.transparent,
                border: Border.all(color: Colors.transparent),
                borderRadius: BorderRadius.circular(AppSpacing.tileRadius),
              ),
              child: SizedBox.square(
                dimension: 24,
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: IconTheme(
                    data: IconThemeData(color: foreground, size: 24),
                    child: icon,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 3),
            // The always-visible tool name.
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: foreground,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

// The Home screen's main New Video action: the design's fixed
// blue-to-cyan gradient card with an icon tile and white
// words. The gradient is the DESIGN's, not the picked
// accent's — the hero looks the same whatever accent the user
// chose (the accent tints smaller shell highlights instead).
class PrimaryCard extends StatelessWidget {
  // Creates the primary Home action card.
  const PrimaryCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.actionKey,
  });

  // The card's large action icon.
  final IconData icon;

  // The card's exact title.
  final String title;

  // The card's exact supporting line.
  final String subtitle;

  // The card tap action.
  final VoidCallback onTap;

  // The key tests use to press the card itself.
  final Key? actionKey;

  @override
  Widget build(BuildContext context) {
    // Words on the hero gradient are white, per the design.
    const onGradient = Colors.white;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppSpacing.cardRadius)),
      ),
      child: Ink(
        decoration: const BoxDecoration(gradient: AppGradients.hero),
        child: InkWell(
          key: actionKey,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // A translucent white tile keeps the icon in
                // the same visual family as the other Home doors.
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: onGradient.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(icon, size: 26, color: onGradient),
                ),
                const SizedBox(height: 14),
                // The action title in the design's hero size.
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 22,
                    height: 1.15,
                    fontWeight: FontWeight.w600,
                    color: onGradient,
                  ),
                ),
                const SizedBox(height: 4),
                // The supporting line stays readable on the gradient.
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.35,
                    color: onGradient.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// A uniform Home one-job door: surface card, soft-grey icon
// tile with the accent icon, clear title and a muted
// supporting line. A door may instead carry a brand MARK
// image (wave 67: the PlayCut door wears its black/yellow
// play-button mark in the same 40-pixel tile).
class DoorCard extends StatelessWidget {
  // Creates one Home door card.
  const DoorCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.actionKey,
    this.markAsset,
  });

  // The door's icon (shown unless a mark image is given).
  final IconData icon;

  // The door's brand mark image asset, when it has one
  // (wave 67): drawn inside the icon tile in place of the
  // icon glyph, clipped to the tile's rounded corners.
  final String? markAsset;

  // The door's exact title.
  final String title;

  // The door's exact supporting line.
  final String subtitle;

  // The door tap action.
  final VoidCallback onTap;

  // The key tests use to press the card itself.
  final Key? actionKey;

  @override
  Widget build(BuildContext context) {
    // The accent appears in the icon only, over the theme's
    // soft container tile, keeping the doors calm and uniform
    // beside the gradient hero.
    final scheme = Theme.of(context).colorScheme;
    final accent = scheme.primary;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: actionKey,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The shared 40-pixel icon tile: the accent icon,
              // or the door's brand mark image when it carries
              // one (wave 67), clipped to the same corners.
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                clipBehavior: Clip.antiAlias,
                child: markAsset != null
                    ? Image.asset(markAsset!, fit: BoxFit.cover)
                    : Icon(icon, size: 22, color: accent),
              ),
              const SizedBox(height: 12),
              // Door titles are compact but still clearly tappable.
              Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  height: 1.2,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 4),
              // Supporting words use the muted metadata style.
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.35,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// The editor's primary action pill: the design's cyan gradient
// with white bold text — the video editor's Export and the
// photo editor's Save wear it. It is a real FilledButton under
// the gradient (same size, same states, same finders), with its
// own background made transparent so the gradient shows
// through; while disabled the whole pill dims instead.
class GradientPillButton extends StatelessWidget {
  // Creates a gradient pill button.
  const GradientPillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.buttonKey,
  });

  // The button's exact words ("Export", "Save").
  final String label;

  // The tap action, or null while the action is unavailable.
  final VoidCallback? onPressed;

  // The key carried by the inner button, so existing finders
  // (header-export, photo-save) keep addressing the button
  // itself.
  final Key? buttonKey;

  @override
  Widget build(BuildContext context) {
    // Disabled reads as the same pill at half strength.
    return Opacity(
      opacity: onPressed == null ? 0.45 : 1,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: AppGradients.export,
          borderRadius: BorderRadius.all(Radius.circular(999)),
        ),
        child: FilledButton(
          // The key stays on the button itself.
          key: buttonKey,
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            // Transparent fills let the gradient show through in
            // every state; the splash still uses the foreground.
            backgroundColor: Colors.transparent,
            disabledBackgroundColor: Colors.transparent,
            shadowColor: Colors.transparent,
            foregroundColor: Colors.white,
            disabledForegroundColor: Colors.white,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(999)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            minimumSize: const Size(88, 42),
            textStyle: const TextStyle(
              // The design font, named explicitly: a styleFrom
              // text style does not inherit the theme's family.
              fontFamily: 'Inter',
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          child: Text(label),
        ),
      ),
    );
  }
}

// The Before/After tag (wave 56): the small dark pill that
// stands on a preview picture while the untouched original is
// on show, naming what the user is looking at. Shared by the
// video Filters panel's compare strip and the photo editor's
// preview, so both surfaces speak the same one word.
class OriginalTag extends StatelessWidget {
  // Creates the tag.
  const OriginalTag({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        // A dark scrim pill, readable over any picture.
        color: Colors.black.withValues(alpha: 0.62),
        borderRadius: BorderRadius.circular(8),
      ),
      child: const Text(
        'Original',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
    );
  }
}

// The Before/After hold button (wave 56): a pill the user
// presses AND HOLDS to see the original picture, letting go
// to return to their edit — a hold, never a toggle, so the
// comparison can never be left on by accident. It reports raw
// pointer down/up/cancel through a Listener (no gesture arena:
// the hold starts the instant the finger lands), and tints
// itself with the theme accent while held. Shared by the
// video Filters panel's compare strip and the photo editor's
// preview.
class HoldOriginalButton extends StatelessWidget {
  // Creates the hold button.
  const HoldOriginalButton({
    super.key,
    required this.held,
    required this.onHoldStart,
    required this.onHoldEnd,
    this.buttonKey,
  });

  // True while the finger is down (the accent-tinted state).
  final bool held;

  // The finger landed: the original should come on show.
  final VoidCallback onHoldStart;

  // The finger left (or the gesture was cancelled): the edit
  // returns.
  final VoidCallback onHoldEnd;

  // A key so tests can press the very button.
  final Key? buttonKey;

  @override
  Widget build(BuildContext context) {
    // The accent while held, the dark scrim at rest; the words
    // and the eye flip with it so the held state reads at a
    // glance.
    final accent = Theme.of(context).colorScheme.primary;
    final foreground = held ? Colors.black : Colors.white;
    return Listener(
      onPointerDown: (_) => onHoldStart(),
      onPointerUp: (_) => onHoldEnd(),
      onPointerCancel: (_) => onHoldEnd(),
      child: Container(
        key: buttonKey,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: held ? accent : Colors.black.withValues(alpha: 0.62),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.visibility_outlined, size: 15, color: foreground),
            const SizedBox(width: 5),
            Text(
              'Hold to see the original',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: foreground,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
