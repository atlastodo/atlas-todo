// Saved filters (spec/filters.md F-2, F-3), after apps/mobile/src/screens/FiltersScreen.tsx,
// FilterScreen.tsx and ui/FilterHelp.tsx. The query language is lib/core/filter_query.dart.

import '../widgets/sheet.dart' show openOnce, isPhone;

import 'package:material_ui/material_ui.dart';

import '../../core/filter_query.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../nav.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../icons.dart';
import '../../core/strings.dart';

class FiltersScreen extends StatelessWidget {
  const FiltersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final filters = store.filters;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: tr('Filters'),
          actions: [
            if (filters.isNotEmpty)
              FilledButton.icon(
                onPressed: () => showFilterEditor(context),
                icon: const Icon(Icons.add, size: 18),
                label: Text(tr('New filter')),
              ),
          ],
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
            children: [
              ContentWidth(
                maxWidth: 820,
                child: filters.isEmpty
                    ? Column(
                        children: [
                          EmptyState(
                            icon: Icons.filter_list,
                            title: tr('No saved filters yet'),
                            message: tr(
                              'A filter is a saved query, like “p1 & due:week” or “@errand | #Home”.',
                            ),
                          ),
                          FilledButton.icon(
                            onPressed: () => showFilterEditor(context),
                            icon: const Icon(Icons.add, size: 18),
                            label: Text(tr('New filter')),
                          ),
                        ],
                      )
                    : Container(
                        decoration: BoxDecoration(
                          border: Border.all(color: c.border),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          children: [
                            for (var i = 0; i < filters.length; i++) ...[
                              if (i > 0) Divider(height: 1, color: c.divider),
                              _FilterRow(filter: filters[i]),
                            ],
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FilterRow extends StatelessWidget {
  const _FilterRow({required this.filter});
  final SavedFilter filter;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final f = filter;
    final parsed = parseFilter(f.query);
    final count = parsed.ok ? store.filterTasks(parsed.ast!).length : null;
    return Hover(
      cursor: SystemMouseCursors.click,
      builder: (_, h) => GestureDetector(
        onTap: () => Nav.of(context).go(Destination(DestKind.filter, f.id)),
        child: Container(
          color: h ? c.hover : null,
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
          child: Row(
            children: [
              Icon(
                iconFor(f.icon, fallback: Icons.filter_list),
                color: hex(f.color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      f.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(
                      f.query,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12.5,
                        color: parsed.ok ? c.faint : c.danger,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                count == null ? 'invalid' : '$count',
                style: TextStyle(
                  color: count == null ? c.danger : c.muted,
                  fontSize: 13,
                ),
              ),
              const SizedBox(width: 4),
              IconBtn(
                icon: store.isFavoriteFilter(f)
                    ? Icons.star
                    : Icons.star_border,
                color: store.isFavoriteFilter(f)
                    ? const Color(0xFFF59E0B)
                    : c.faint,
                size: 20,
                tooltip: tr('Favorite'),
                onTap: () => store.toggleFavoriteFilter(f),
              ),
              IconBtn(
                icon: Icons.edit_outlined,
                size: 20,
                tooltip: tr('Edit filter'),
                onTap: () => showFilterEditor(context, filter: f),
              ),
              IconBtn(
                icon: Icons.delete_outline,
                size: 20,
                tooltip: tr('Delete filter'),
                onTap: () {
                  store.deleteFilter(f);
                  toast(
                    context,
                    tr('Deleted “{{name}}”', {'name': f.name}),
                    action: tr('Undo'),
                    onAction: () => store.restoreItem(TrashKind.filter, f.id),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The filter composer: a dialog on wide screens, a full page on phones. Returns the saved filter.
Future<SavedFilter?> showFilterEditor(
  BuildContext context, {
  SavedFilter? filter,
  String initialQuery = '',
}) => openOnce(context, 'filter-editor', () {
  final store = context.readStore;
  if (!isPhone(context)) {
    return showDialog<SavedFilter>(
      context: context,
      builder: (_) => Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640, maxHeight: 760),
          child: FilterEditor(filter: filter, initialQuery: initialQuery),
        ),
      ),
    );
  }
  return Navigator.of(context).push<SavedFilter>(
    MaterialPageRoute(
      builder: (_) => StoreScope(
        store: store,
        child: Scaffold(
          body: SafeArea(
            child: FilterEditor(filter: filter, initialQuery: initialQuery),
          ),
        ),
      ),
    ),
  );
});

class FilterEditor extends StatefulWidget {
  const FilterEditor({super.key, this.filter, this.initialQuery = ''});
  final SavedFilter? filter;
  final String initialQuery;
  @override
  State<FilterEditor> createState() => _FilterEditorState();
}

class _FilterEditorState extends State<FilterEditor> {
  late final _name = TextEditingController(text: widget.filter?.name ?? '');
  late final _query = TextEditingController(
    text: widget.filter?.query ?? widget.initialQuery,
  );
  late String _color = widget.filter?.color ?? '#6366f1';
  late String _icon = widget.filter?.icon.isNotEmpty == true
      ? widget.filter!.icon
      : 'filter';
  bool _help = false;

  @override
  void dispose() {
    _name.dispose();
    _query.dispose();
    super.dispose();
  }

  void _save(FilterParseResult parsed) {
    final store = context.readStore;
    final name = _name.text.trim();
    final query = _query.text.trim();
    final f = widget.filter;
    SavedFilter saved;
    if (f == null) {
      saved = store.addFilter(name, query, _color);
      if (_icon != 'filter') store.updateFilter(saved, (x) => x.icon = _icon);
    } else {
      store.updateFilter(f, (x) {
        x.name = name;
        x.query = query;
        x.color = _color;
        x.icon = _icon == 'filter' && x.icon.isEmpty ? '' : _icon;
      });
      saved = f;
    }
    Navigator.pop(context, saved);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final query = _query.text.trim();
    final parsed = parseFilter(query);
    final valid = query.isNotEmpty && parsed.ok;
    final canSave = valid && _name.text.trim().isNotEmpty;
    final matches = valid ? store.filterTasks(parsed.ast!) : const <Task>[];
    final mono = TextStyle(
      fontFamily: 'monospace',
      fontSize: 13.5,
      color: c.text,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.filter == null ? tr('New filter') : tr('Edit filter'),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconBtn(
                icon: Icons.close,
                tooltip: tr('Close'),
                onTap: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            children: [
              TextField(
                controller: _name,
                autofocus: widget.filter == null,
                decoration: InputDecoration(
                  labelText: tr('Filter name'),
                  hintText: tr('Hot this week'),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _query,
                style: mono,
                decoration: InputDecoration(
                  labelText: tr('Filter query'),
                  hintText: 'p1 & due:week',
                  errorText: query.isEmpty || parsed.ok ? null : parsed.error,
                  suffixIcon: IconButton(
                    tooltip: tr('Syntax help'),
                    icon: Icon(_help ? Icons.help : Icons.help_outline),
                    onPressed: () => setState(() => _help = !_help),
                  ),
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => canSave ? _save(parsed) : null,
              ),
              // F-3: point at where the query stops making sense.
              if (query.isNotEmpty && !parsed.ok)
                Padding(
                  padding: const EdgeInsets.only(top: 8, left: 4),
                  child: Text(
                    '$query\n${' ' * (parsed.at ?? 0).clamp(0, query.length)}^',
                    style: mono.copyWith(color: c.danger, height: 1.2),
                  ),
                ),
              if (_help)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: FilterHelp(),
                ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final col in projectColors)
                    GestureDetector(
                      onTap: () => setState(() => _color = col),
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: hex(col),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: col == _color ? c.text : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              IconChoice(
                value: _icon,
                color: hex(_color),
                onChanged: (v) => setState(() => _icon = v),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(child: Caps(tr('Preview'), color: c.faint)),
                  if (valid)
                    Text(
                      tr('{{count}} matching', {'count': matches.length}),
                      style: TextStyle(color: c.muted, fontSize: 13),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              if (!valid)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    tr('Enter a valid query to preview'),
                    style: TextStyle(color: c.faint),
                  ),
                )
              else if (matches.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    tr('Nothing matches yet'),
                    style: TextStyle(color: c.faint),
                  ),
                )
              else
                for (final t in matches.take(30))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Icon(
                          Icons.circle_outlined,
                          size: 16,
                          color: priorityColors[t.priority] ?? c.faint,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            t.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(tr('Cancel')),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: canSave ? () => _save(parsed) : null,
                child: Text(widget.filter == null ? tr('Create') : tr('Save')),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The syntax panel (F-3), after ui/FilterHelp.tsx.
class FilterHelp extends StatelessWidget {
  const FilterHelp({super.key});

  static List<(String, String)> get rows => [
    ('p1 … p4', tr('Priority')),
    ('@errand', tr('Has the label')),
    ('#Home', tr('In the project')),
    ('due:today', tr('Also tomorrow, week, overdue, none')),
    ('due before:2027-01-31', tr('Due before a date')),
    ('dentist', tr('Title contains the text')),
    ('a & b', tr('Both')),
    ('a | b', tr('Either')),
    ('!a', tr('Not')),
    ('(a | b) & c', tr('Grouping')),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.raised,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (q, what) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  SizedBox(
                    width: 180,
                    child: Text(
                      q,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13,
                        color: c.accentText,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      what,
                      style: TextStyle(color: c.muted, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
