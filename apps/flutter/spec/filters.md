# Filters

Ported from 0.1 (React Native; the files are in git history, before the Flutter app replaced them): `screens/FiltersScreen.tsx`, `FilterScreen.tsx`, `ui/FilterHelp.tsx`; core `filterQuery.ts`.
Flutter: `lib/core/filter_query.dart` (vectors), `lib/ui/screens/filters.dart`.

- **F-1** A query language: `p1`, `@label`, `#project`, `due:today|tomorrow|week|overdue|none`, `due before:…`,
  free text, combined with `&`, `|`, `!` and parentheses.
- **F-2** Filters screen lists saved filters with their query and live count; + New filter.
- **F-3** The editor validates as you type and points at the error position; the Save button is off while invalid.
  A help panel lists the syntax.
- **F-4** Opening a filter shows its matches, grouped like the other lists, with Edit in the header.
- **F-7** The query sits in an editable field at the top of the filter's page: a query that parses
  saves itself after a pause (or on Enter); one that does not shows its error and is not saved
  (`filter_inline_test`). Filters wear icons (IC-1, spec/projects.md).
- **F-5** Saved filters show in the sidebar. Favourite filters are kept like favourite projects
  (P-7): `filter:<id>` in the `favorites` map, an older filter's flag counting until then.

Checklist: ✅ F-7 · ✅ F-1…F-5 (tests: test/filters_screen_test.dart, ported from FilterScreen.test.tsx and
FiltersScreen.test.tsx; the sidebar lists favourite filters, or all when none is a favourite)
