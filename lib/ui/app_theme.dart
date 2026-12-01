// app_theme.dart — the ONE visual source of truth for Editor.
//
// Wave 28 implements the approved design (sal's go, 2026-11-30):
// CapCut's grammar and smoothness blended with Instagram Edits'
// minimal cleanliness, from the SMOOTH PLUS concept set. The app
// lives in TWO WORLDS:
//
//   * SHELL (light) — Home, Templates, Library, Me, Settings and
//     every other non-editor screen: white background, near-black
//     text, soft-grey rounded tiles, hairline borders, soft
//     shadows, and a blue-to-cyan gradient on the "New Video"
//     hero. Built by buildShellTheme.
//   * EDITOR (dark) — the video editor and the photo editor and
//     everything they open: near-black background, dark panels,
//     white line icons, and ONE accent — the design cyan —
//     reserved for the Export pill, selection outlines, slider
//     fills and the open tool's tint. Built by buildEditorTheme.
//
// ACCENT SCOPING (deliberate, do not "fix"): the Settings accent
// picker still works, but the picked accent tints SHELL highlights
// only (bottom-nav active state, links, primary buttons on shell
// screens). The editor ALWAYS uses the design cyan, picked or
// not, because in the editor cyan is a functional signal — it
// marks Export and the current selection — not a decoration.

import 'package:material_ui/material_ui.dart';

// The fixed DARK surfaces and text colours of the editor world.
// Screens in the editor read these tokens (and the editor theme)
// instead of inventing local colours.
abstract final class AppColors {
  // The editor page background: the design's near-black.
  static const Color background = Color(0xFF0A0A0A);

  // The standard panel and card surface in the editor.
  static const Color surface = Color(0xFF1C1C1E);

  // The deepest surface: bottom sheets and panel rows sit a
  // touch darker than the panels themselves.
  static const Color surfaceLow = Color(0xFF17171B);

  // A raised surface for controls, menus and dark pills (the
  // header's size chip, disabled buttons).
  static const Color surfaceRaised = Color(0xFF26262B);

  // Hairlines and dividers in the editor.
  static const Color divider = Color(0xFF2A2A30);

  // Primary text in the editor.
  static const Color text = Color(0xFFFFFFFF);

  // Secondary text, metadata and small print in the editor.
  static const Color muted = Color(0xFFB9B9C2);

  // The preview stage stays pure black so picture colours read
  // exactly as they will after export.
  static const Color preview = Color(0xFF000000);

  // THE editor accent: the design cyan. Fixed by the design —
  // the Settings accent picker never recolours the editor.
  static const Color editorAccent = Color(0xFF00D9C5);
}

// The fixed LIGHT surfaces and text colours of the shell world.
abstract final class ShellColors {
  // The shell page background: plain white, per the design.
  static const Color background = Color(0xFFFFFFFF);

  // Card surface: white, lifted off the page by a soft shadow
  // and a hairline (see buildShellTheme's card theme).
  static const Color surface = Color(0xFFFFFFFF);

  // The soft-grey fill of tiles, shortcut squares and icon chips.
  static const Color tile = Color(0xFFF2F3F5);

  // A slightly deeper grey for disabled fills and pressed rows.
  static const Color tileDeep = Color(0xFFECEEF1);

  // Hairlines and dividers in the shell.
  static const Color divider = Color(0xFFE4E7EC);

  // Primary text in the shell.
  static const Color text = Color(0xFF111111);

  // Secondary text and metadata in the shell.
  static const Color muted = Color(0xFF565D66);

  // The faintest text: timestamps, hints, inactive nav labels.
  static const Color sub = Color(0xFF7C828B);
}

// The design's two signature gradients, shared by both worlds'
// hero moments.
abstract final class AppGradients {
  // The shell hero: the "New Video" card's diagonal blue-to-cyan
  // sweep (#3A8DFF → #1E9BFF → #00CFFF in the concepts).
  static const LinearGradient hero = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF3A8DFF), Color(0xFF1E9BFF), Color(0xFF00CFFF)],
  );

  // The editor's Export pill: the cyan sweep (#00E5C7 → #00C9DC
  // → #00B8D9 in the concepts), white bold text on top.
  static const LinearGradient export = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [Color(0xFF00E5C7), Color(0xFF00C9DC), Color(0xFF00B8D9)],
  );
}

// The spacing and corner scale shared by every screen.
abstract final class AppSpacing {
  // Page padding on shell and scrolling screens.
  static const double page = 20;

  // Vertical space between major sections.
  static const double section = 24;

  // Standard card content padding.
  static const double card = 16;

  // The standard card corner — and the top corner of sheets,
  // which the design rounds at the same generous radius.
  static const double cardRadius = 24;

  // The standard tile and preview corner.
  static const double tileRadius = 20;

  // The standard button and input corner.
  static const double controlRadius = 12;
}

// Returns a readable foreground for text and icons placed on an
// accent fill: near-black on light accents, white on dark ones.
Color onAccentColor(Color accent) =>
    accent.computeLuminance() > 0.52 ? const Color(0xFF101014) : Colors.white;

// The Inter-led type scale, shared by both worlds. Inter is
// bundled with the app; the platform Roboto remains a fallback
// if a device cannot load it. [muted] colours the small print.
TextTheme _textTheme({required Color onSurface, required Color muted}) {
  // The family every style in the scale uses.
  const fontFamily = 'Inter';
  return TextTheme(
    displayLarge: TextStyle(
      fontFamily: fontFamily,
      fontSize: 32,
      height: 1.12,
      fontWeight: FontWeight.w700,
      color: onSurface,
    ),
    displayMedium: TextStyle(
      fontFamily: fontFamily,
      fontSize: 28,
      height: 1.15,
      fontWeight: FontWeight.w700,
      color: onSurface,
    ),
    displaySmall: TextStyle(
      fontFamily: fontFamily,
      fontSize: 24,
      height: 1.2,
      fontWeight: FontWeight.w600,
      color: onSurface,
    ),
    headlineLarge: TextStyle(
      fontFamily: fontFamily,
      fontSize: 22,
      height: 1.25,
      fontWeight: FontWeight.w600,
      color: onSurface,
    ),
    headlineMedium: TextStyle(
      fontFamily: fontFamily,
      fontSize: 20,
      height: 1.3,
      fontWeight: FontWeight.w600,
      color: onSurface,
    ),
    headlineSmall: TextStyle(
      fontFamily: fontFamily,
      fontSize: 18,
      height: 1.35,
      fontWeight: FontWeight.w600,
      color: onSurface,
    ),
    titleLarge: TextStyle(
      fontFamily: fontFamily,
      fontSize: 22,
      height: 1.25,
      fontWeight: FontWeight.w600,
      color: onSurface,
    ),
    titleMedium: TextStyle(
      fontFamily: fontFamily,
      fontSize: 15.5,
      height: 1.3,
      fontWeight: FontWeight.w600,
      color: onSurface,
    ),
    titleSmall: TextStyle(
      fontFamily: fontFamily,
      fontSize: 14,
      height: 1.3,
      fontWeight: FontWeight.w500,
      color: onSurface,
    ),
    bodyLarge: TextStyle(
      fontFamily: fontFamily,
      fontSize: 16,
      height: 1.45,
      color: onSurface,
    ),
    bodyMedium: TextStyle(
      fontFamily: fontFamily,
      fontSize: 14.5,
      height: 1.45,
      color: onSurface,
    ),
    bodySmall: TextStyle(
      fontFamily: fontFamily,
      fontSize: 12,
      height: 1.4,
      color: muted,
    ),
    labelLarge: TextStyle(
      fontFamily: fontFamily,
      fontSize: 14,
      height: 1.25,
      fontWeight: FontWeight.w500,
      color: onSurface,
    ),
    labelMedium: TextStyle(
      fontFamily: fontFamily,
      fontSize: 12,
      height: 1.25,
      fontWeight: FontWeight.w500,
      letterSpacing: 0.2,
      color: onSurface,
    ),
    labelSmall: TextStyle(
      fontFamily: fontFamily,
      fontSize: 11,
      height: 1.25,
      fontWeight: FontWeight.w500,
      letterSpacing: 0.2,
      color: onSurface,
    ),
  );
}

// Shared rounded rectangle used by cards and panels.
const _cardShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(AppSpacing.cardRadius)),
);

// Shared rounded rectangle used by buttons and inputs.
const _controlShape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(AppSpacing.controlRadius)),
);

// Builds the EDITOR world's theme: dark, with the design cyan
// as its only accent. Takes no accent on purpose — the editor's
// cyan is fixed by the design (see the accent-scoping note at
// the top of this file). The shell wraps the editor routes in
// this theme when it pushes them, so everything the editor
// opens — dialogs, sheets, menus — inherits the dark world.
ThemeData buildEditorTheme() {
  // The one accent of the editor world.
  const accent = AppColors.editorAccent;
  // The foreground that remains legible on the cyan.
  final onAccent = onAccentColor(accent);
  // The explicit colour scheme: fixed dark surfaces, cyan accent.
  const scheme = ColorScheme(
    brightness: Brightness.dark,
    primary: accent,
    onPrimary: Color(0xFF101014),
    primaryContainer: Color(0x2E00D9C5),
    onPrimaryContainer: AppColors.text,
    secondary: accent,
    onSecondary: Color(0xFF101014),
    secondaryContainer: AppColors.surfaceRaised,
    onSecondaryContainer: AppColors.text,
    tertiary: accent,
    onTertiary: Color(0xFF101014),
    error: Color(0xFFFF6B6B),
    onError: Color(0xFF1A0505),
    errorContainer: Color(0xFF3A1719),
    onErrorContainer: Color(0xFFFFD7D7),
    surface: AppColors.surface,
    onSurface: AppColors.text,
    onSurfaceVariant: AppColors.muted,
    surfaceContainerLowest: AppColors.background,
    surfaceContainerLow: AppColors.surfaceLow,
    surfaceContainer: AppColors.surface,
    surfaceContainerHigh: AppColors.surfaceRaised,
    surfaceContainerHighest: AppColors.surfaceRaised,
    outline: AppColors.divider,
    outlineVariant: AppColors.divider,
    shadow: Colors.black,
    scrim: Colors.black,
    inverseSurface: AppColors.text,
    onInverseSurface: AppColors.background,
    inversePrimary: accent,
    surfaceTint: Colors.transparent,
  );

  // The type scale in the editor's colours.
  final textTheme = _textTheme(onSurface: AppColors.text, muted: AppColors.muted);

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.background,
    canvasColor: AppColors.background,
    fontFamily: 'Inter',
    fontFamilyFallback: const ['Roboto'],
    textTheme: textTheme,
    primaryTextTheme: textTheme,
    iconTheme: const IconThemeData(color: AppColors.text, size: 24),
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.background,
      foregroundColor: AppColors.text,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      toolbarHeight: 60,
      titleTextStyle: textTheme.titleLarge,
      iconTheme: const IconThemeData(color: AppColors.text, size: 24),
      // Header action icons (the Settings gear) are white line
      // icons in the design — the cyan lives on the Export pill,
      // not on the chrome around it.
      actionsIconTheme: const IconThemeData(color: AppColors.text, size: 24),
    ),
    cardTheme: const CardThemeData(
      color: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: _cardShape,
      clipBehavior: Clip.antiAlias,
    ),
    listTileTheme: ListTileThemeData(
      tileColor: Colors.transparent,
      selectedTileColor: accent.withValues(alpha: 0.10),
      iconColor: accent,
      textColor: AppColors.text,
      titleTextStyle: textTheme.titleSmall?.copyWith(fontSize: 15),
      subtitleTextStyle: textTheme.bodySmall,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      minTileHeight: 58,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppSpacing.tileRadius)),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: AppColors.divider,
      thickness: 1,
      space: 1,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surfaceRaised,
      labelStyle: textTheme.bodyMedium?.copyWith(color: AppColors.muted),
      hintStyle: textTheme.bodyMedium?.copyWith(color: AppColors.muted),
      floatingLabelStyle: textTheme.labelMedium?.copyWith(color: accent),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppSpacing.controlRadius)),
        borderSide: BorderSide(color: AppColors.divider),
      ),
      enabledBorder: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppSpacing.controlRadius)),
        borderSide: BorderSide(color: AppColors.divider),
      ),
      focusedBorder: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppSpacing.controlRadius)),
        borderSide: BorderSide(color: accent, width: 1.4),
      ),
      errorBorder: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppSpacing.controlRadius)),
        borderSide: BorderSide(color: Color(0xFFFF6B6B)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.disabled)
                ? AppColors.surfaceRaised
                : accent),
        foregroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.disabled) ? AppColors.muted : onAccent),
        textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        ),
        shape: const WidgetStatePropertyAll(_controlShape),
        elevation: const WidgetStatePropertyAll(0),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.disabled)
                ? AppColors.surfaceRaised
                : accent),
        foregroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.disabled) ? AppColors.muted : onAccent),
        textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        ),
        shape: const WidgetStatePropertyAll(_controlShape),
        elevation: const WidgetStatePropertyAll(0),
        shadowColor: const WidgetStatePropertyAll(Colors.transparent),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        backgroundColor:
            const WidgetStatePropertyAll(AppColors.surfaceRaised),
        foregroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.disabled)
                ? AppColors.muted
                : AppColors.text),
        textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        ),
        side: const WidgetStatePropertyAll(
          BorderSide(color: AppColors.divider),
        ),
        shape: const WidgetStatePropertyAll(_controlShape),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.disabled) ? AppColors.muted : accent),
        textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
        minimumSize: const WidgetStatePropertyAll(Size(40, 44)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
        shape: const WidgetStatePropertyAll(_controlShape),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.disabled)
                ? AppColors.muted
                : AppColors.text),
        iconSize: const WidgetStatePropertyAll(24),
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
          ),
        ),
      ),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 4,
      activeTrackColor: accent,
      inactiveTrackColor: Colors.white.withValues(alpha: 0.12),
      secondaryActiveTrackColor: accent.withValues(alpha: 0.55),
      thumbColor: Colors.white,
      overlayColor: accent.withValues(alpha: 0.16),
      valueIndicatorColor: AppColors.surfaceRaised,
      valueIndicatorTextStyle: textTheme.labelMedium,
      thumbShape: const AccentRingSliderThumbShape(),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
      tickMarkShape: const RoundSliderTickMarkShape(tickMarkRadius: 1.5),
      activeTickMarkColor: onAccent.withValues(alpha: 0.65),
      inactiveTickMarkColor: AppColors.muted,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return AppColors.muted;
        if (states.contains(WidgetState.selected)) return accent;
        return AppColors.muted;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return AppColors.surfaceRaised;
        }
        if (states.contains(WidgetState.selected)) {
          return accent.withValues(alpha: 0.38);
        }
        return AppColors.surfaceRaised;
      }),
      trackOutlineColor: const WidgetStatePropertyAll(AppColors.divider),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected)
                ? accent.withValues(alpha: 0.18)
                : AppColors.surfaceRaised),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return AppColors.muted;
          return states.contains(WidgetState.selected)
              ? accent
              : AppColors.text;
        }),
        side: WidgetStateProperty.resolveWith((states) => BorderSide(
              color: states.contains(WidgetState.selected)
                  ? accent
                  : AppColors.divider,
            )),
        textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
        shape: const WidgetStatePropertyAll(_controlShape),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: AppColors.surfaceRaised,
      selectedColor: accent.withValues(alpha: 0.20),
      disabledColor: AppColors.surface,
      labelStyle: textTheme.labelLarge?.copyWith(color: AppColors.text),
      secondaryLabelStyle: textTheme.labelLarge?.copyWith(color: accent),
      checkmarkColor: accent,
      side: const BorderSide(color: AppColors.divider),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppSpacing.controlRadius)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: accent.withValues(alpha: 0.20),
      indicatorShape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(999)),
      ),
      height: 68,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? accent
                : AppColors.muted,
            size: 24,
          )),
      labelTextStyle: WidgetStateProperty.resolveWith((states) =>
          textTheme.labelSmall?.copyWith(
            color: states.contains(WidgetState.selected)
                ? accent
                : AppColors.muted,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w500,
          )),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppSpacing.cardRadius)),
      ),
      titleTextStyle: textTheme.headlineSmall,
      contentTextStyle: textTheme.bodyMedium,
      actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.surfaceLow,
      modalBackgroundColor: AppColors.surfaceLow,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      modalElevation: 0,
      showDragHandle: true,
      dragHandleColor: AppColors.muted,
      dragHandleSize: Size(36, 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSpacing.cardRadius),
        ),
      ),
      clipBehavior: Clip.antiAlias,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.surfaceRaised,
      contentTextStyle: textTheme.bodyMedium?.copyWith(color: AppColors.text),
      actionTextColor: accent,
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppSpacing.controlRadius)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: AppColors.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      textStyle: textTheme.bodyMedium,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppSpacing.tileRadius)),
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: accent,
      linearTrackColor: Color(0x1AFFFFFF),
      circularTrackColor: Color(0x1AFFFFFF),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected)
              ? accent
              : Colors.transparent),
      checkColor: WidgetStatePropertyAll(onAccent),
      side: const BorderSide(color: AppColors.muted),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(4)),
      ),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected)
              ? accent
              : AppColors.muted),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: AppColors.surfaceRaised,
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: textTheme.labelMedium?.copyWith(color: AppColors.text),
    ),
  );
}

// Builds the SHELL world's theme: light, around the user's
// picked accent. The accent reaches only shell highlights —
// primary buttons, the bottom nav's active state, links, focus
// rings — because the editor world's cyan is fixed (see the
// accent-scoping note at the top of this file).
ThemeData buildShellTheme(int accentArgb) {
  // The accent selected in Settings → Appearance.
  final accent = Color(accentArgb);
  // The foreground that remains legible on that accent.
  final onAccent = onAccentColor(accent);
  // The explicit colour scheme: fixed light surfaces, one accent.
  final scheme = ColorScheme(
    brightness: Brightness.light,
    primary: accent,
    onPrimary: onAccent,
    primaryContainer: accent.withValues(alpha: 0.12),
    onPrimaryContainer: ShellColors.text,
    secondary: accent,
    onSecondary: onAccent,
    secondaryContainer: ShellColors.tile,
    onSecondaryContainer: ShellColors.text,
    tertiary: accent,
    onTertiary: onAccent,
    error: const Color(0xFFB3261E),
    onError: Colors.white,
    errorContainer: const Color(0xFFF9DEDC),
    onErrorContainer: const Color(0xFF410E0B),
    surface: ShellColors.surface,
    onSurface: ShellColors.text,
    onSurfaceVariant: ShellColors.muted,
    surfaceContainerLowest: ShellColors.surface,
    surfaceContainerLow: const Color(0xFFF7F8FA),
    surfaceContainer: ShellColors.tile,
    surfaceContainerHigh: ShellColors.tileDeep,
    surfaceContainerHighest: ShellColors.tile,
    outline: ShellColors.divider,
    outlineVariant: ShellColors.divider,
    shadow: Colors.black,
    scrim: Colors.black,
    inverseSurface: AppColors.surface,
    onInverseSurface: AppColors.text,
    inversePrimary: accent,
    surfaceTint: Colors.transparent,
  );

  // The type scale in the shell's colours.
  final textTheme = _textTheme(onSurface: ShellColors.text, muted: ShellColors.muted);

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    colorScheme: scheme,
    scaffoldBackgroundColor: ShellColors.background,
    canvasColor: ShellColors.background,
    fontFamily: 'Inter',
    fontFamilyFallback: const ['Roboto'],
    textTheme: textTheme,
    primaryTextTheme: textTheme,
    iconTheme: const IconThemeData(color: ShellColors.text, size: 24),
    appBarTheme: AppBarTheme(
      backgroundColor: ShellColors.background,
      foregroundColor: ShellColors.text,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      toolbarHeight: 60,
      titleTextStyle: textTheme.titleLarge,
      iconTheme: const IconThemeData(color: ShellColors.text, size: 24),
      actionsIconTheme: IconThemeData(color: accent, size: 24),
    ),
    // Shell cards are white on white: the design lifts them with
    // a soft shadow and a hairline edge instead of a grey fill.
    cardTheme: CardThemeData(
      color: ShellColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 2,
      shadowColor: Colors.black.withValues(alpha: 0.08),
      margin: EdgeInsets.zero,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppSpacing.cardRadius)),
        side: BorderSide(color: ShellColors.divider),
      ),
      clipBehavior: Clip.antiAlias,
    ),
    listTileTheme: ListTileThemeData(
      tileColor: Colors.transparent,
      selectedTileColor: accent.withValues(alpha: 0.08),
      iconColor: accent,
      textColor: ShellColors.text,
      titleTextStyle: textTheme.titleSmall?.copyWith(fontSize: 15),
      subtitleTextStyle: textTheme.bodySmall,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      minTileHeight: 58,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppSpacing.tileRadius)),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: ShellColors.divider,
      thickness: 1,
      space: 1,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: ShellColors.tile,
      labelStyle: textTheme.bodyMedium?.copyWith(color: ShellColors.muted),
      hintStyle: textTheme.bodyMedium?.copyWith(color: ShellColors.muted),
      floatingLabelStyle: textTheme.labelMedium?.copyWith(color: accent),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      border: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppSpacing.controlRadius)),
        borderSide: BorderSide(color: ShellColors.divider),
      ),
      enabledBorder: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppSpacing.controlRadius)),
        borderSide: BorderSide(color: ShellColors.divider),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(AppSpacing.controlRadius)),
        borderSide: BorderSide(color: accent, width: 1.4),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(AppSpacing.controlRadius)),
        borderSide: BorderSide(color: scheme.error),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.disabled)
                ? ShellColors.tileDeep
                : accent),
        foregroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.disabled) ? ShellColors.sub : onAccent),
        textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        ),
        shape: const WidgetStatePropertyAll(_controlShape),
        elevation: const WidgetStatePropertyAll(0),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.disabled)
                ? ShellColors.tileDeep
                : accent),
        foregroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.disabled) ? ShellColors.sub : onAccent),
        textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        ),
        shape: const WidgetStatePropertyAll(_controlShape),
        elevation: const WidgetStatePropertyAll(0),
        shadowColor: const WidgetStatePropertyAll(Colors.transparent),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
        foregroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.disabled)
                ? ShellColors.sub
                : ShellColors.text),
        textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        ),
        side: const WidgetStatePropertyAll(
          BorderSide(color: ShellColors.divider),
        ),
        shape: const WidgetStatePropertyAll(_controlShape),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.disabled) ? ShellColors.sub : accent),
        textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
        minimumSize: const WidgetStatePropertyAll(Size(40, 44)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
        shape: const WidgetStatePropertyAll(_controlShape),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.disabled)
                ? ShellColors.sub
                : ShellColors.text),
        iconSize: const WidgetStatePropertyAll(24),
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
          ),
        ),
      ),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 4,
      activeTrackColor: accent,
      inactiveTrackColor: Colors.black.withValues(alpha: 0.10),
      secondaryActiveTrackColor: accent.withValues(alpha: 0.55),
      thumbColor: Colors.white,
      overlayColor: accent.withValues(alpha: 0.12),
      // The value bubble stays a dark chip in both worlds, so
      // its text is set to white explicitly.
      valueIndicatorColor: AppColors.surface,
      valueIndicatorTextStyle:
          textTheme.labelMedium?.copyWith(color: Colors.white),
      thumbShape: const AccentRingSliderThumbShape(),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
      tickMarkShape: const RoundSliderTickMarkShape(tickMarkRadius: 1.5),
      activeTickMarkColor: onAccent.withValues(alpha: 0.65),
      inactiveTickMarkColor: ShellColors.sub,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return const Color(0xFFC4C9D1);
        }
        if (states.contains(WidgetState.selected)) return accent;
        return Colors.white;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return ShellColors.tileDeep;
        if (states.contains(WidgetState.selected)) {
          return accent.withValues(alpha: 0.35);
        }
        return ShellColors.divider;
      }),
      trackOutlineColor: const WidgetStatePropertyAll(Color(0xFFD4D8DE)),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected)
                ? accent.withValues(alpha: 0.12)
                : ShellColors.surface),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return ShellColors.sub;
          return states.contains(WidgetState.selected)
              ? accent
              : ShellColors.text;
        }),
        side: WidgetStateProperty.resolveWith((states) => BorderSide(
              color: states.contains(WidgetState.selected)
                  ? accent
                  : ShellColors.divider,
            )),
        textStyle: WidgetStatePropertyAll(textTheme.labelLarge),
        shape: const WidgetStatePropertyAll(_controlShape),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: ShellColors.tile,
      selectedColor: accent.withValues(alpha: 0.15),
      disabledColor: ShellColors.tileDeep,
      labelStyle: textTheme.labelLarge?.copyWith(color: ShellColors.text),
      secondaryLabelStyle: textTheme.labelLarge?.copyWith(color: accent),
      checkmarkColor: accent,
      side: const BorderSide(color: ShellColors.divider),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppSpacing.controlRadius)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    ),
    // The shell's bottom nav: white bar, the active destination
    // in the picked accent, the rest in quiet grey.
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: ShellColors.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: accent.withValues(alpha: 0.14),
      indicatorShape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(999)),
      ),
      height: 68,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? accent
                : const Color(0xFF8B9096),
            size: 24,
          )),
      labelTextStyle: WidgetStateProperty.resolveWith((states) =>
          textTheme.labelSmall?.copyWith(
            color: states.contains(WidgetState.selected)
                ? accent
                : const Color(0xFF8B9096),
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w500,
          )),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: ShellColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppSpacing.cardRadius)),
      ),
      titleTextStyle: textTheme.headlineSmall,
      contentTextStyle: textTheme.bodyMedium,
      actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: ShellColors.surface,
      modalBackgroundColor: ShellColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      modalElevation: 0,
      showDragHandle: true,
      dragHandleColor: Color(0xFFC4C9D1),
      dragHandleSize: Size(36, 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSpacing.cardRadius),
        ),
      ),
      clipBehavior: Clip.antiAlias,
    ),
    // Shell snackbars are dark floating toasts — the one dark
    // element the light world keeps, so messages read at a
    // glance over any content.
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.surface,
      contentTextStyle: textTheme.bodyMedium?.copyWith(color: Colors.white),
      actionTextColor: accent,
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppSpacing.controlRadius)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: ShellColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      textStyle: textTheme.bodyMedium,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(AppSpacing.tileRadius)),
      ),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: accent,
      linearTrackColor: Colors.black.withValues(alpha: 0.08),
      circularTrackColor: Colors.black.withValues(alpha: 0.08),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected)
              ? accent
              : Colors.transparent),
      checkColor: WidgetStatePropertyAll(onAccent),
      side: const BorderSide(color: ShellColors.sub),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(4)),
      ),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected)
              ? accent
              : ShellColors.sub),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(8),
      ),
      textStyle: textTheme.labelMedium?.copyWith(color: Colors.white),
    ),
  );
}

// The slider thumb: a white 11-radius disc with a fine accent
// ring, so the control reads as part of this app rather than as a
// stock Material slider. In the editor the ring is the design
// cyan — these thumbs are the Trim panel's "handles" in the
// approved design (the trim UI's sliders wear them).
class AccentRingSliderThumbShape extends SliderComponentShape {
  // Creates the shared slider thumb shape.
  const AccentRingSliderThumbShape();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(22, 22);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    // The canvas receiving the thumb.
    final canvas = context.canvas;
    // A soft shadow separates the white thumb from bright video.
    final shadowPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.35)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
    canvas.drawCircle(center + const Offset(0, 1), 11, shadowPaint);
    // The white disc itself.
    final fillPaint = Paint()..color = sliderTheme.thumbColor ?? Colors.white;
    canvas.drawCircle(center, 11, fillPaint);
    // The accent ring uses the active track colour, which the
    // theme sets to the world's accent.
    final ringPaint = Paint()
      ..color = sliderTheme.activeTrackColor ?? Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    canvas.drawCircle(center, 10, ringPaint);
  }
}
