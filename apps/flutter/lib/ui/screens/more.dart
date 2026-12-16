import 'package:material_ui/material_ui.dart';

import '../../data/store.dart';
import '../theme.dart';
import '../nav.dart';
import '../widgets/common.dart';
import '../widgets/sheet.dart';
import '../widgets/task_row.dart';
import 'lists.dart';
import '../../core/strings.dart';

export 'calendar.dart';
export 'filters.dart';
export 'habits.dart';
export 'settings.dart';
export 'stats.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final results = store.search(_ctrl.text);
    return ListPage(
      title: tr('Search'),
      quickAdd: TextField(
        controller: _ctrl,
        autofocus: true,
        onChanged: (_) => setState(() {}),
        style: const TextStyle(fontSize: 16),
        decoration: InputDecoration(
          hintText: tr('Search tasks and notes…  (Ctrl+K)'),
          prefixIcon: Icon(Icons.search, color: c.faint),
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
        ),
      ),
      body: _ctrl.text.trim().isEmpty
          ? EmptyState(
              icon: Icons.search,
              title: tr('Find anything'),
              message: tr('Matches titles and notes, open and completed.'),
            )
          : results.isEmpty
          ? EmptyState(icon: Icons.search_off, title: tr('No matches'))
          // PERF-1: results are built as they scroll into view.
          : LazyRows(
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 4),
                  child: Caps(tr('Results'), trailing: '${results.length}'),
                ),
                for (final t in results)
                  TaskTile(key: ValueKey(t.id), task: t, showProject: true),
              ],
            ),
    );
  }
}

/// N-9: Search on phones, a sheet with the field focused and the keyboard up. A result opens its
/// task.
Future<void> showSearchSheet(BuildContext context) =>
    openOnce(context, 'search', () {
      final nav = Nav.of(context);
      return showSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        useSafeArea: true,
        builder: (ctx) => Nav(
          current: nav.current,
          go: (d) {
            Navigator.pop(ctx);
            nav.go(d);
          },
          openTask: (t) {
            Navigator.pop(ctx);
            nav.openTask(t);
          },
          child: SizedBox(
            height: MediaQuery.sizeOf(ctx).height * 0.9,
            child: const _SearchSheet(),
          ),
        ),
      );
    });

class _SearchSheet extends StatefulWidget {
  const _SearchSheet();
  @override
  State<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<_SearchSheet> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final q = _ctrl.text.trim();
    final results = q.isEmpty ? const [] : store.search(_ctrl.text);
    return Column(
      key: const ValueKey('search-sheet'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: TextField(
            key: const ValueKey('search-field'),
            controller: _ctrl,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onChanged: (_) => setState(() {}),
            style: const TextStyle(fontSize: 16),
            decoration: InputDecoration(
              hintText: tr('Search tasks and notes…'),
              prefixIcon: Icon(Icons.search, color: c.faint),
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
        ),
        Expanded(
          child: q.isEmpty
              ? EmptyState(
                  icon: Icons.search,
                  title: tr('Find anything'),
                  message: tr('Matches titles and notes, open and completed.'),
                )
              : results.isEmpty
              ? EmptyState(icon: Icons.search_off, title: tr('No matches'))
              : ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    12,
                    0,
                    12,
                    16 + MediaQuery.viewInsetsOf(context).bottom,
                  ),
                  children: [
                    for (final t in results)
                      TaskTile(key: ValueKey(t.id), task: t, showProject: true),
                  ],
                ),
        ),
      ],
    );
  }
}
