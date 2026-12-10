// SE-1b: every text colour readable on its surface, white on accent fills, and a chosen option a
// solid accent, in both themes and with every accent.

import 'package:atlas/ui/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// WCAG 2 contrast ratio.
double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (x > y ? x + 0.05 : y + 0.05) / (x > y ? y + 0.05 : x + 0.05);
}

void main() {
  for (final accent in accents.keys) {
    for (final dark in [false, true]) {
      final mode = '$accent, ${dark ? 'dark' : 'light'}';
      test('SE-1b: text reads at 4.5:1 or more ($mode)', () {
        final c = AtlasColors.of(accent, dark);
        for (final (name, fg) in [
          ('text', c.text),
          ('muted', c.muted),
          ('faint', c.faint),
          ('accentText', c.accentText),
          ('danger', c.danger),
          ('success', c.success),
        ]) {
          for (final bg in [c.bg, c.surface]) {
            expect(contrast(fg, bg), greaterThanOrEqualTo(4.5), reason: name);
          }
        }
        expect(contrast(Colors.white, c.accent), greaterThanOrEqualTo(4.5));
      });

      test(
        'SE-1b: Material controls take white on the accent, and a chosen chip is the accent ($mode)',
        () {
          final c = AtlasColors.of(accent, dark);
          final t = buildTheme(accent, dark);
          expect(t.colorScheme.primary, c.accent);
          expect(t.colorScheme.onPrimary, Colors.white);
          expect(t.colorScheme.secondaryContainer, c.accent);
          expect(t.colorScheme.onSecondaryContainer, Colors.white);
          final filled = t.filledButtonTheme.style!;
          expect(filled.backgroundColor!.resolve({}), c.accent);
          expect(filled.foregroundColor!.resolve({}), Colors.white);
          expect(
            t.textButtonTheme.style!.foregroundColor!.resolve({}),
            c.accentText,
          );
          expect(t.chipTheme.selectedColor, c.accent);
          expect(
            WidgetStateProperty.resolveAs(t.chipTheme.labelStyle!.color, {
              WidgetState.selected,
            }),
            Colors.white,
          );
        },
      );
    }
  }
}
