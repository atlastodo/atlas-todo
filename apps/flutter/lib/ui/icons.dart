// IC-1: the icons a project, filter, habit or routine can wear, keyed by todo-core's
// PROJECT_ICON_NAMES so the name syncs with atlas-todo.

import 'widgets/sheet.dart' show openOnce;

import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import '../core/strings.dart';

const entityIcons = <String, IconData>{
  'filter': Icons.filter_list,
  'hash': Icons.tag,
  'briefcase': Icons.work_outline,
  'home': Icons.home_outlined,
  'heart': Icons.favorite_border,
  'star': Icons.star_border,
  'book': Icons.menu_book_outlined,
  'code': Icons.code,
  'music': Icons.music_note_outlined,
  'cart': Icons.shopping_cart_outlined,
  'plane': Icons.flight_outlined,
  'dumbbell': Icons.fitness_center,
  'school': Icons.school_outlined,
  'palette': Icons.palette_outlined,
  'rocket': Icons.rocket_launch_outlined,
  'coffee': Icons.coffee_outlined,
  'leaf': Icons.eco_outlined,
  'folder': Icons.folder_outlined,
};

/// The icon for [name], or [fallback] when it is unset or unknown (a name another client wrote).
IconData iconFor(String? name, {IconData fallback = Icons.tag}) =>
    entityIcons[name] ?? fallback;

/// A grid of the icons; returns the chosen name.
Future<String?> pickIcon(
  BuildContext context, {
  String? current,
  Color? color,
}) => openOnce(context, 'pick-icon', () {
  final c = context.c;
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('Icon')),
      content: SizedBox(
        width: 320,
        child: Wrap(
          key: const ValueKey('icon-picker'),
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final e in entityIcons.entries)
              Tooltip(
                message: e.key,
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => Navigator.pop(ctx, e.key),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: e.key == current ? c.selected : null,
                      border: Border.all(
                        color: e.key == current
                            ? (color ?? c.accent)
                            : c.border,
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(e.value, color: color ?? c.muted),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
});

/// The icons in a wrap, for editors: [value] is outlined; tapping one picks it.
class IconChoice extends StatelessWidget {
  const IconChoice({
    super.key,
    required this.value,
    required this.onChanged,
    this.color,
  });
  final String value;
  final ValueChanged<String> onChanged;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        for (final e in entityIcons.entries)
          Semantics(
            button: true,
            selected: e.key == value,
            label: tr('Icon {{name}}', {'name': e.key}),
            child: InkWell(
              key: ValueKey('icon-${e.key}'),
              borderRadius: BorderRadius.circular(8),
              onTap: () => onChanged(e.key),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: e.key == value ? c.selected : null,
                  border: Border.all(
                    color: e.key == value
                        ? (color ?? c.accent)
                        : Colors.transparent,
                    width: 1.5,
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  e.value,
                  size: 19,
                  color: e.key == value ? (color ?? c.accent) : c.muted,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
