// Colours and theme, after packages/todo-core/src/theme.ts (Tailwind neutral + six accents).

import 'package:material_ui/material_ui.dart';

Color hex(String s) =>
    Color(int.parse('ff${s.replaceFirst('#', '')}', radix: 16));

const accents = <String, Map<int, String>>{
  'indigo': {
    50: '#eef2ff',
    100: '#e0e7ff',
    200: '#c7d2fe',
    300: '#a5b4fc',
    400: '#818cf8',
    500: '#6366f1',
    600: '#4f46e5',
    700: '#4338ca',
    900: '#312e81',
    950: '#1e1b4b',
  },
  'blue': {
    50: '#eff6ff',
    100: '#dbeafe',
    200: '#bfdbfe',
    300: '#93c5fd',
    400: '#60a5fa',
    500: '#3b82f6',
    600: '#2563eb',
    700: '#1d4ed8',
    900: '#1e3a8a',
    950: '#172554',
  },
  'violet': {
    50: '#f5f3ff',
    100: '#ede9fe',
    200: '#ddd6fe',
    300: '#c4b5fd',
    400: '#a78bfa',
    500: '#8b5cf6',
    600: '#7c3aed',
    700: '#6d28d9',
    900: '#4c1d95',
    950: '#2e1065',
  },
  'emerald': {
    50: '#ecfdf5',
    100: '#d1fae5',
    200: '#a7f3d0',
    300: '#6ee7b7',
    400: '#34d399',
    500: '#10b981',
    600: '#047857',
    700: '#065f46',
    900: '#064e3b',
    950: '#022c22',
  },
  'amber': {
    50: '#fffbeb',
    100: '#fef3c7',
    200: '#fde68a',
    300: '#fcd34d',
    400: '#fbbf24',
    500: '#f59e0b',
    600: '#b45309',
    700: '#92400e',
    900: '#78350f',
    950: '#451a03',
  },
  'rose': {
    50: '#fff1f2',
    100: '#ffe4e6',
    200: '#fecdd3',
    300: '#fda4af',
    400: '#fb7185',
    500: '#f43f5e',
    600: '#e11d48',
    700: '#be123c',
    900: '#881337',
    950: '#4c0519',
  },
};

const priorityColors = {
  1: Color(0xFFEF4444),
  2: Color(0xFFF97316),
  3: Color(0xFF3B82F6),
};

/// The app's semantic colours, read with `context.c`.
@immutable
class AtlasColors extends ThemeExtension<AtlasColors> {
  const AtlasColors({
    required this.bg,
    required this.surface,
    required this.raised,
    required this.border,
    required this.divider,
    required this.text,
    required this.muted,
    required this.faint,
    required this.hover,
    required this.selected,
    required this.accent,
    required this.accentText,
    required this.accentSoft,
    required this.danger,
    required this.success,
    required this.dark,
  });

  final Color bg,
      surface,
      raised,
      border,
      divider,
      text,
      muted,
      faint,
      hover,
      selected;
  final Color accent, accentText, accentSoft, danger, success;
  final bool dark;

  factory AtlasColors.of(String accentName, bool dark) {
    final a = accents[accentName] ?? accents['indigo']!;
    if (dark) {
      return AtlasColors(
        bg: hex('#0a0a0a'),
        surface: hex('#171717'),
        raised: hex('#1f1f1f'),
        border: hex('#2e2e2e'),
        divider: hex('#232323'),
        text: hex('#f5f5f5'),
        // SE-1b: secondary and faint text read at 4.5:1 or more on the surface.
        muted: hex('#b3b3b3'),
        faint: hex('#8f8f8f'),
        hover: hex('#1c1c1c'),
        selected: hex('#262626'),
        // SE-1b: dark enough for white on it; text in the accent is the light shade.
        accent: hex(a[600]!),
        accentText: hex(a[300]!),
        accentSoft: hex(a[950]!),
        danger: hex('#f87171'),
        success: hex('#34d399'),
        dark: true,
      );
    }
    return AtlasColors(
      bg: Colors.white,
      surface: Colors.white,
      raised: hex('#fafafa'),
      border: hex('#e5e5e5'),
      divider: hex('#f0f0f0'),
      text: hex('#171717'),
      muted: hex('#525252'),
      // SE-1b: a shade under neutral-500 and red-600, so they read on a selected row too.
      faint: hex('#6e6e6e'),
      hover: hex('#fafafa'),
      selected: hex('#f5f5f5'),
      accent: hex(a[600]!),
      accentText: hex(a[700]!),
      accentSoft: hex(a[50]!),
      danger: hex('#d32222'),
      success: hex('#047857'),
      dark: false,
    );
  }

  @override
  AtlasColors copyWith() => this;

  @override
  AtlasColors lerp(AtlasColors? other, double t) {
    if (other == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AtlasColors(
      bg: l(bg, other.bg),
      surface: l(surface, other.surface),
      raised: l(raised, other.raised),
      border: l(border, other.border),
      divider: l(divider, other.divider),
      text: l(text, other.text),
      muted: l(muted, other.muted),
      faint: l(faint, other.faint),
      hover: l(hover, other.hover),
      selected: l(selected, other.selected),
      accent: l(accent, other.accent),
      accentText: l(accentText, other.accentText),
      accentSoft: l(accentSoft, other.accentSoft),
      danger: l(danger, other.danger),
      success: l(success, other.success),
      dark: t < 0.5 ? dark : other.dark,
    );
  }
}

extension AtlasTheme on BuildContext {
  AtlasColors get c => Theme.of(this).extension<AtlasColors>()!;
}

ThemeData buildTheme(String accent, bool dark) {
  final c = AtlasColors.of(accent, dark);
  final base = ThemeData(
    useMaterial3: true,
    // N-21, TO-1: every text style starts from Inter, also those the theme builds itself (toasts,
    // tooltips, chips), so on the web none falls back to per-glyph fonts.
    fontFamily: 'Inter',
    brightness: dark ? Brightness.dark : Brightness.light,
    colorScheme: ColorScheme.fromSeed(
      seedColor: c.accent,
      brightness: dark ? Brightness.dark : Brightness.light,
      primary: c.accent,
      // SE-1b: white on every accent fill, and a chosen option (chips, the tab bar's indicator)
      // is the accent itself, never the generated palette's dim containers.
      onPrimary: Colors.white,
      secondaryContainer: c.accent,
      onSecondaryContainer: Colors.white,
      surface: c.surface,
    ),
    scaffoldBackgroundColor: c.bg,
    splashFactory: NoSplash.splashFactory,
    dividerColor: c.border,
  );
  final text = base.textTheme.apply(
    fontFamily: 'Inter',
    bodyColor: c.text,
    displayColor: c.text,
  );
  final chipLabel = Typography.englishLike2021.labelLarge!.merge(
    text.labelLarge,
  );
  return base.copyWith(
    textTheme: text,
    extensions: [c],
    dividerTheme: DividerThemeData(color: c.divider, thickness: 1, space: 1),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 500),
      decoration: BoxDecoration(
        color: dark ? c.selected : c.text,
        borderRadius: BorderRadius.circular(6),
      ),
      textStyle: TextStyle(
        fontFamily: 'Inter',
        color: dark ? c.text : Colors.white,
        fontSize: 12,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: c.border),
      ),
      elevation: 6,
      textStyle: TextStyle(fontFamily: 'Inter', color: c.text, fontSize: 14),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(c.surface),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: c.border),
          ),
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? c.selected : c.text,
      contentTextStyle: TextStyle(
        fontFamily: 'Inter',
        fontSize: 14,
        color: dark ? c.text : Colors.white,
      ),
      actionTextColor: dark ? c.accentText : hex(accents[accent]![300]!),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      width: 420,
    ),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      hintStyle: TextStyle(color: c.faint),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: c.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: c.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: c.accent, width: 1.5),
      ),
    ),
    // HV-1: Material's icon buttons hover like the app's own (IconBtn): a rounded square.
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        hoverColor: c.selected,
        highlightColor: c.selected,
      ),
    ),
    // SE-1b: text in the accent uses its readable shade; fills take white.
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: c.accentText),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(foregroundColor: c.accentText),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.accent,
        foregroundColor: Colors.white,
        disabledBackgroundColor: c.selected,
        disabledForegroundColor: c.faint,
      ),
    ),
    // SE-1b: a chosen chip is a solid accent fill with white text; the rest are outlined.
    chipTheme: ChipThemeData(
      selectedColor: c.accent,
      checkmarkColor: Colors.white,
      backgroundColor: Colors.transparent,
      side: WidgetStateBorderSide.resolveWith(
        (s) => BorderSide(
          color: s.contains(WidgetState.selected)
              ? c.accent
              : (dark ? hex('#404040') : hex('#d4d4d4')),
        ),
      ),
      // N-21: a chip theme's label style replaces Material's own, so it starts from the theme's
      // label style with the sizes Material adds to it at run time.
      labelStyle: chipLabel.copyWith(
        color: WidgetStateColor.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.white : c.muted,
        ),
      ),
      secondaryLabelStyle: chipLabel.copyWith(color: Colors.white),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStatePropertyAll(c.border),
      radius: const Radius.circular(8),
    ),
  );
}
