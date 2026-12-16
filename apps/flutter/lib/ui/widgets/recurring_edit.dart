// RE-1: an edit to a recurring task asks whether it is for this occurrence or the whole series
// (atlas-todo's RecurringEditModal). Plain tasks are edited at once.

import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../core/strings.dart';

/// Applies [edit] to [t]; for an open recurring task with a due date, first asks the scope. A
/// cancelled prompt changes nothing.
Future<void> editScoped(
  BuildContext context,
  Task t,
  void Function(Task) edit,
) async {
  final store = context.readStore;
  if (t.recurrence == null || t.dueAt == null || t.isCompleted) {
    store.updateTask(t, edit);
    return;
  }
  Haptics.selection();
  final thisOnly = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const ValueKey('recurring-edit'),
      title: Text(tr('Edit recurring task')),
      content: Text(
        tr('Do you want to edit just this task, or this and all future tasks?'),
      ),
      actionsOverflowDirection: VerticalDirection.down,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(tr('Cancel')),
        ),
        OutlinedButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(tr('This and future tasks')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(tr('Just this task')),
        ),
      ],
    ),
  );
  if (thisOnly == null) return;
  store.editRecurring(t, edit, thisOnly: thisOnly);
}
