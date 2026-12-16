// IC-1: icons for projects, filters, habits and routines.

import 'package:atlas/data/models.dart';
import 'package:atlas/ui/icons.dart';
import 'package:atlas/ui/shell.dart';
import 'package:atlas/ui/widgets/pickers.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  test('icons round-trip; defaults and unknown names fall back', () {
    expect(
      Project.fromJson({'id': 'p', 'name': 'x', 'icon': 'rocket'}).icon,
      'rocket',
    );
    expect(Project.fromJson({'id': 'p', 'name': 'x', 'icon': ''}).icon, 'hash');
    expect(iconFor('no-such-icon'), Icons.tag);
    expect(iconFor('', fallback: Icons.filter_list), Icons.filter_list);
    final g = Habit(
      id: 'g',
      name: 'R',
      color: '#000000',
      createdAt: 0,
      kind: HabitKind.group,
    );
    expect(g.icon, 'folder');
    expect(Habit.fromJson({...g.toJson(), 'icon': 'leaf'}).icon, 'leaf');
    expect(
      SavedFilter.fromJson({'id': 'f', 'name': 'F', 'query': 'today'}).icon,
      '',
    );
  });

  testWidgets('a project picks an icon in its editor; the sidebar shows it', (
    tester,
  ) async {
    final store = await pumpApp(tester);
    final p = store.activeProjects.first;
    editProjectDialog(
      tester.element(find.byType(PageHeader).first),
      projectId: p.id,
    );
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('icon-rocket')));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(store.project(p.id)!.icon, 'rocket');
    expect(
      find.descendant(
        of: find.byType(Sidebar),
        matching: find.byIcon(Icons.rocket_launch_outlined),
      ),
      findsWidgets,
    );
  });
}
