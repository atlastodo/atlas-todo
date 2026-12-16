// SE-1b: every text colour readable on its surface, white on accent fills, and a chosen option a
// solid accent, in both themes and with every accent.

import 'package:atlas/ui/theme.dart';
import 'package:flutter/rendering.dart';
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
          // On the plain surfaces, and on the highlighted ones rows and the sidebar sit on
          // (hover, a selected sidebar item, a selected task row).
          for (final (bgName, bg) in [
            ('bg', c.bg),
            ('surface', c.surface),
            (
              'raised',
              c.raised,
            ), // dialogs and sheets, where placeholders sit too
            ('hover', c.hover),
            ('selected', c.selected),
            ('accentSoft', c.accentSoft),
          ]) {
            expect(
              contrast(fg, bg),
              greaterThanOrEqualTo(4.5),
              reason: '$name on $bgName',
            );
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

  testWidgets(
    "N-21: Material's own controls set their text in Inter at a size of the theme's",
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(accents.keys.first, false),
          home: Scaffold(
            body: Column(
              children: [
                ChoiceChip(
                  label: const Text('1 week before'),
                  selected: false,
                  onSelected: (_) {},
                ),
                ChoiceChip(
                  label: const Text('1 day before'),
                  selected: true,
                  onSelected: (_) {},
                ),
                const Tooltip(message: 'Tip', child: Text('Hover me')),
                const TextField(decoration: InputDecoration(hintText: 'Hint')),
                PopupMenuButton<int>(
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 1, child: Text('Menu item')),
                  ],
                  child: const Text('Open menu'),
                ),
                Builder(
                  builder: (ctx) => TextButton(
                    onPressed: () => ScaffoldMessenger.of(ctx)
                        .showSnackBar(const SnackBar(content: Text('Snack'))),
                    child: const Text('Show snack'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      void inInter(String label) {
        final style = tester
            .renderObject<RenderParagraph>(find.text(label).last)
            .text
            .style;
        expect(style?.fontFamily, 'Inter', reason: label);
        expect(style?.fontSize, isNotNull, reason: label);
      }

      for (final label in ['1 week before', '1 day before', 'Hint']) {
        inInter(label);
      }
      await tester.longPress(find.text('Hover me'));
      await tester.pump(const Duration(milliseconds: 300));
      inInter('Tip');
      await tester.tap(find.text('Show snack'));
      await tester.pump(const Duration(milliseconds: 300));
      inInter('Snack');
      await tester.tap(find.text('Open menu'));
      await tester.pumpAndSettle();
      inInter('Menu item');
    },
  );
}
