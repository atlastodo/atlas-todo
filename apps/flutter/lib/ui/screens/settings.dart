// Settings (spec/settings.md SE-1…8), after apps/mobile/src/screens/SettingsScreen.tsx and
// screens/settings/*. Wide: a section list beside one section. Phones: the list, then a section page.

import '../../data/storage_persist.dart' show storageEvictable;
import '../storage_explainer.dart';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:flutter/services.dart';

import '../../core/activity.dart'
    show activityRetentionOptions, effectiveActivityRetention;
import '../../core/swipe.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../nav.dart';
import '../palette.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/sheet.dart' show isPhone, openOnce;
import 'account.dart';
import 'account_security.dart';
import 'api_tokens.dart';
import '../../core/format.dart';
import '../../core/iana_zone.dart';
import '../../data/transfer.dart';
import '../file_io.dart';
import '../../sync/account_controller.dart';
import '../widgets/import_other.dart';
import 'admin.dart';
import '../widgets/reminders.dart' show showPermissionsSheet;
import '../onboarding.dart';
import '../../core/strings.dart';

enum SettingsSection {
  account,
  appearance,
  sidebar,
  tasks,
  calendar,
  notifications,
  features,
  labels,
  data,
  about,
  admin,
}

Map<SettingsSection, (IconData, String)> get _sectionInfo => {
  SettingsSection.account: (Icons.cloud_outlined, tr('Account & sync')),
  SettingsSection.appearance: (Icons.palette_outlined, tr('Appearance')),
  SettingsSection.sidebar: (Icons.menu, tr('Sidebar')),
  SettingsSection.tasks: (Icons.swipe_outlined, tr('Tasks & gestures')),
  SettingsSection.calendar: (Icons.schedule, tr('Calendar & time')),
  SettingsSection.notifications: (
    Icons.notifications_none,
    tr('Notifications'),
  ),
  SettingsSection.features: (Icons.tune, tr('Features')),
  SettingsSection.labels: (Icons.label_outline, tr('Labels')),
  SettingsSection.data: (Icons.storage_outlined, tr('Data')),
  SettingsSection.about: (Icons.info_outline, tr('About')),
  SettingsSection.admin: (Icons.admin_panel_settings_outlined, tr('Admin')),
};

/// A fixed sample moment for the format previews: 8 Oct 2026, 14:30.
final _sample = DateTime(2026, 10, 8, 14, 30).millisecondsSinceEpoch;

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  /// N-20: the section is part of the view (`Destination(settings, 'appearance')`), so the URL
  /// keeps it and a reload comes back to it.
  SettingsSection get _section {
    final s = SettingsSection.values
        .asNameMap()[Nav.maybeOf(context)?.current.id];
    return s != null && _sections.contains(s) ? s : SettingsSection.account;
  }

  /// AD-1: Admin only for an account the server marks as one.
  List<SettingsSection> get _sections => [
    for (final s in SettingsSection.values)
      if (s != SettingsSection.admin ||
          (AccountScope.maybeOf(context)?.isAdmin ?? false))
        s,
  ];

  void _show(SettingsSection s) =>
      Nav.maybeOf(context)?.go(Destination(DestKind.settings, s.name));

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final wide = !isPhone(context);
    Widget sectionTile(
      SettingsSection s, {
      required bool selected,
      required VoidCallback onTap,
    }) {
      final (icon, label) = _sectionInfo[s]!;
      return ListTile(
        dense: true,
        selected: selected,
        selectedTileColor: c.selected,
        selectedColor: c.accentText,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        leading: Icon(icon, size: 20),
        title: Text(label, style: const TextStyle(fontSize: 15)),
        trailing: wide ? null : Icon(Icons.chevron_right, color: c.faint),
        onTap: onTap,
      );
    }

    // SE-P-1: phones switch sections in place with a horizontal pill bar.
    if (!wide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeader(title: tr('Settings')),
          SizedBox(
            height: 44,
            child: ListView(
              key: const ValueKey('settings-pills'),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              children: [
                for (final s in _sections)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      showCheckmark: false,
                      // SE-1b: the theme's chip colours; the icon follows the label.
                      avatar: Icon(
                        _sectionInfo[s]!.$1,
                        size: 17,
                        color: s == _section ? Colors.white : c.muted,
                      ),
                      label: Text(_sectionInfo[s]!.$2),
                      selected: s == _section,
                      shape: const StadiumBorder(),
                      onSelected: (_) => _show(s),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                _SectionBody(key: ValueKey(_section), section: _section),
              ],
            ),
          ),
        ],
      );
    }
    return Column(
      children: [
        PageHeader(title: tr('Settings')),
        Expanded(
          // N-17: Tab goes through the section's own rows first, then the section list, each as
          // a whole rather than alternating by height.
          child: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FocusTraversalOrder(
                  order: const NumericFocusOrder(2),
                  child: FocusTraversalGroup(
                    child: SizedBox(
                      width: 240,
                      child: ListView(
                        key: const ValueKey('settings-sections'),
                        padding: const EdgeInsets.fromLTRB(16, 8, 8, 24),
                        children: [
                          for (final s in _sections)
                            sectionTile(
                              s,
                              selected: s == _section,
                              onTap: () => _show(s),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: FocusTraversalOrder(
                    order: const NumericFocusOrder(1),
                    child: FocusTraversalGroup(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 8, 28, 40),
                        children: [
                          ContentWidth(
                            maxWidth: 720,
                            child: _SectionBody(
                              key: ValueKey(_section),
                              section: _section,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A setting: label and description, with its control beside it, or under it when there is no room.
/// SE-9: the width of the column every row's control sits in, so values line up down the page.
const _dropdownWidth = 220.0;

class _Row extends StatelessWidget {
  const _Row(this.label, this.control, {this.description});
  final String label;
  final String? description;
  final Widget control;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: const TextStyle(fontSize: 15)),
        if (description != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              description!,
              style: TextStyle(color: c.faint, fontSize: 12.5),
            ),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: box.maxWidth < 560
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  text,
                  const SizedBox(height: 10),
                  // SE-9: under the label, at the row's right edge.
                  Align(
                    alignment: Alignment.centerRight,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      reverse: true,
                      child: control,
                    ),
                  ),
                ],
              )
            : Row(
                children: [
                  Expanded(child: text),
                  const SizedBox(width: 16),
                  // SE-9: every control at the row's right edge.
                  control,
                ],
              ),
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle(
    this.label,
    this.value,
    this.onChanged, {
    this.description,
    this.semanticLabel,
  });
  final String label;
  final String? description;
  final bool value;
  final ValueChanged<bool> onChanged;

  /// What a screen reader calls the switch, when not just [label] ("Today in menu").
  final String? semanticLabel;
  @override
  Widget build(BuildContext context) => _Row(
    label,
    Semantics(
      container: true,
      label: semanticLabel ?? label,
      child: Switch(value: value, onChanged: onChanged),
    ),
    description: description,
  );
}

/// SE-2: which projects and folders the sidebar and phone menu show; folds away.
class _ProjectsInMenu extends StatefulWidget {
  const _ProjectsInMenu();
  @override
  State<_ProjectsInMenu> createState() => _ProjectsInMenuState();
}

class _ProjectsInMenuState extends State<_ProjectsInMenu> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final rows = store.projectRows(expandAll: true);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() => _open = !_open),
          child: _Row(
            tr('Projects in menu'),
            Icon(_open ? Icons.expand_less : Icons.expand_more),
            description: tr('Choose which projects appear in the sidebar.'),
          ),
        ),
        if (_open && rows.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 13),
            child: Text(tr('No projects yet')),
          ),
        if (_open)
          for (final r in rows)
            Padding(
              padding: EdgeInsets.only(left: 16.0 * r.depth),
              child: _Toggle(
                r.project.name,
                store.prefs.inMenu(r.project.id),
                (on) =>
                    store.setPrefs((x) => x.projectPinned[r.project.id] = on),
                semanticLabel: tr('{{name}} in menu', {'name': r.project.name}),
              ),
            ),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card(this.children);
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(14),
      ),
      // HV-1: a row's hover keeps to the card's rounded corners.
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(13),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) Divider(color: c.divider, height: 1),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

Map<TaskSwipeAction, String> get _swipeLabels => {
  TaskSwipeAction.indent: tr('Indent / outdent'),
  TaskSwipeAction.complete: tr('Complete'),
  TaskSwipeAction.schedule: tr('Reschedule'),
  TaskSwipeAction.delete: tr('Delete'),
  TaskSwipeAction.none: tr('Nothing'),
};

class _SectionBody extends StatelessWidget {
  const _SectionBody({super.key, required this.section});
  final SettingsSection section;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final p = store.prefs;
    final c = context.c;
    Widget dropdown<T>(
      T value,
      Map<T, String> options,
      ValueChanged<T> onChanged,
    ) => SizedBox(
      // SE-9: one width for every dropdown, the value centred and the arrow at the right.
      width: _dropdownWidth,
      child: DropdownButton<T>(
        value: value,
        isExpanded: true,
        selectedItemBuilder: (_) => [
          for (final e in options.values)
            Center(child: Text(e, overflow: TextOverflow.ellipsis)),
        ],
        underline: const SizedBox(),
        borderRadius: BorderRadius.circular(10),
        items: [
          for (final e in options.entries)
            DropdownMenuItem(value: e.key, child: Text(e.value)),
        ],
        onChanged: (v) => v == null ? null : onChanged(v),
      ),
    );

    // AC-4: a server limit caps the activity retention; the picker shows what applies.
    final serverKeep =
        AccountScope.maybeOf(context)?.serverActivityRetentionDays ?? 0;
    final keep = effectiveActivityRetention(
      p.activityRetentionDays,
      serverKeep,
    );

    switch (section) {
      case SettingsSection.account:
        return const Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AccountSection(),
            DevicesSection(),
            PasskeysSection(),
            ApiTokensSection(),
            AccountSecuritySection(),
          ],
        );
      case SettingsSection.appearance:
        return _Card([
          _Row(
            tr('Theme'),
            Segmented<ThemeMode>(
              value: p.themeMode,
              options: [
                (ThemeMode.system, tr('System')),
                (ThemeMode.light, tr('Light')),
                (ThemeMode.dark, tr('Dark')),
              ],
              onChanged: (v) => store.setPrefs((x) => x.themeMode = v),
            ),
            description: tr('System follows your device.'),
          ),
          _Row(
            tr('Accent colour'),
            Wrap(
              spacing: 8,
              children: [
                for (final a in accents.keys)
                  Tooltip(
                    message: a[0].toUpperCase() + a.substring(1),
                    child: GestureDetector(
                      onTap: () => store.setPrefs((x) => x.accent = a),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: hex(accents[a]![500]!),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: a == p.accent
                                  ? c.text
                                  : Colors.transparent,
                              width: 2,
                            ),
                          ),
                          child: a == p.accent
                              ? const Icon(
                                  Icons.check,
                                  size: 16,
                                  color: Colors.white,
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // L10N-1
          _Row(
            tr('Language'),
            KeyedSubtree(
              key: const ValueKey('language'),
              child: dropdown(
                p.language,
                appLanguages,
                (v) => store.setLanguage(v, rootBundle.loadString),
              ),
            ),
            description: tr(
              'The app’s language. Quick add understands dates in it alongside English: “i morgen kl 9”.',
            ),
          ),
        ]);
      case SettingsSection.sidebar:
        return _Card([
          for (final (key, label) in [
            ('today', tr('Today')),
            ('upcoming', tr('Upcoming')),
            ('inbox', tr('Inbox')),
            ('all', tr('All tasks')),
            ('completed', tr('Completed')),
          ])
            _Toggle(
              label,
              !p.hiddenNav.contains(key),
              (on) => store.setPrefs(
                (x) => on ? x.hiddenNav.remove(key) : x.hiddenNav.add(key),
              ),
              semanticLabel: tr('{{name}} in menu', {'name': label}),
            ),
          const _ProjectsInMenu(),
        ]);
      case SettingsSection.tasks:
        return _Card([
          _Row(
            tr('Default home view'),
            dropdown(p.defaultView, {
              'today': tr('Today'),
              'upcoming': tr('Upcoming'),
              'inbox': tr('Inbox'),
              'all': tr('All tasks'),
              'last': tr('Last visited'),
            }, (v) => store.setPrefs((x) => x.defaultView = v)),
            description: tr('Where the app opens.'),
          ),
          _Row(
            tr('Swipe right'),
            dropdown(
              p.swipeRight,
              _swipeLabels,
              (v) => store.setPrefs((x) => x.swipeRight = v),
            ),
            description: tr('What a swipe to the right does on a task.'),
          ),
          _Row(
            tr('Swipe left'),
            dropdown(
              p.swipeLeft,
              _swipeLabels,
              (v) => store.setPrefs((x) => x.swipeLeft = v),
            ),
            description: tr('What a swipe to the left does on a task.'),
          ),
          _Row(
            tr('Undo toast'),
            dropdown(p.toastSeconds, {
              for (final s in const [3, 4, 6, 10])
                s: trn('{{count}} second', '{{count}} seconds', s),
            }, (v) => store.setPrefs((x) => x.toastSeconds = v)),
            description: tr('How long Undo stays available.'),
          ),
          _Toggle(
            tr('Smart dates in quick add'),
            p.smartDates,
            (v) => store.setPrefs((x) => x.smartDates = v),
            description: tr(
              'Recognise phrases like “tomorrow” or “5pm” as a due date when adding a task.',
            ),
          ),
          _Toggle(
            tr('Haptic feedback'),
            p.hapticsEnabled,
            (v) => store.setPrefs((x) => x.hapticsEnabled = v),
            description: tr(
              'Play a subtle vibration on taps, swipes and drags. Phone only.',
            ),
          ),
          _Row(
            tr('Delete my activity after'),
            dropdown(keep, {
              for (final d in activityRetentionOptions(serverKeep))
                d: d == 0 ? tr('Never') : tr('{{days}} days', {'days': d}),
            }, (v) => store.setPrefs((x) => x.activityRetentionDays = v)),
            description: [
              tr(
                'Your own activity entries older than this are deleted on every device. Other members\' entries are theirs to keep.',
              ),
              if (serverKeep > 0)
                tr('This server deletes activity after {{days}} days.', {
                  'days': serverKeep,
                }),
            ].join(' '),
          ),
        ]);
      case SettingsSection.calendar:
        return _Card([
          _Row(
            tr('Week starts on'),
            Segmented<int>(
              value: p.weekStartsOn,
              options: [
                (1, capFirst(weekdaysLongSun0[1])),
                (0, capFirst(weekdaysLongSun0[0])),
                (6, capFirst(weekdaysLongSun0[6])),
              ],
              onChanged: (v) => store.setPrefs((x) => x.weekStartsOn = v),
            ),
          ),
          _Toggle(
            tr('Show week numbers'),
            p.showWeekNumbers,
            (v) => store.setPrefs((x) => x.showWeekNumbers = v),
            description: tr('ISO week numbers in the calendar.'),
          ),
          _Row(
            tr('Time format'),
            dropdown(p.timeFormat, {
              'auto': tr('Auto ({{example}})', {
                'example': formatTime(_sample),
              }),
              '24h': tr('24-hour'),
              '12h': tr('12-hour'),
            }, (v) => store.setPrefs((x) => x.timeFormat = v)),
            description: tr('Auto follows the device clock.'),
          ),
          _Row(
            tr('Date format'),
            dropdown(p.dateFormat, {
              for (final (k, label) in [
                ('auto', tr('Auto')),
                ('short', tr('Short')),
                ('medium', tr('Medium')),
                ('long', tr('Long')),
              ])
                k: tr('{{name}} ({{example}})', {
                  'name': label,
                  'example': formatDateStyled(_sample, style: k),
                }),
            }, (v) => store.setPrefs((x) => x.dateFormat = v)),
            description: tr(
              'How full dates are written. Auto follows the region.',
            ),
          ),
          _Row(
            tr('Region format'),
            dropdown(p.region, {
              '': tr('App default'),
              for (final (tag, label) in regionOptions) tag: label,
            }, (v) => store.setPrefs((x) => x.region = v)),
            description: tr(
              'Day/month order and month names, independent of the language.',
            ),
          ),
          // TZ-1
          _Row(
            tr('Time zone'),
            OutlinedButton(
              key: const ValueKey('timezone-pick'),
              onPressed: () async {
                final z = await pickTimeZone(
                  context,
                  current: p.timezone,
                  device: store.deviceZone,
                );
                if (z != null) store.setPrefs((x) => x.timezone = z);
              },
              child: Text(
                p.timezone.isEmpty
                    ? tr('Device ({{zone}})', {
                        'zone': store.deviceZone ?? tr('local'),
                      })
                    : p.timezone,
              ),
            ),
            description: tr(
              'Where days start and end, and how times are shown. Device follows wherever you are.',
            ),
          ),
        ]);
      case SettingsSection.notifications:
        // RM-4/RM-5
        return _Card([
          _Toggle(
            tr('Reminders'),
            p.remindersEnabled,
            (v) => store.setPrefs((x) => x.remindersEnabled = v),
            description: tr(
              'Task reminders and habit nudges notify you. Off keeps them, silently.',
            ),
          ),
          _Row(
            tr('Permissions'),
            OutlinedButton(
              key: const ValueKey('open-permissions'),
              onPressed: store.reminderService == null
                  ? null
                  : () => showPermissionsSheet(
                      context,
                      store.reminderService!.notifier,
                    ),
              child: Text(tr('Check…')),
            ),
            description: tr(
              'What this device has to allow for reminders to arrive, and on time.',
            ),
          ),
        ]);
      case SettingsSection.features:
        return _Card([
          _Toggle(
            tr('Habits'),
            p.habitsEnabled,
            (v) => store.setPrefs((x) => x.habitsEnabled = v),
            description: tr('Daily and weekly habits with streaks.'),
          ),
          _Toggle(
            tr('Stats'),
            p.statsEnabled,
            (v) => store.setPrefs((x) => x.statsEnabled = v),
            description: tr('Completion charts and streaks.'),
          ),
          _Toggle(
            tr('Focus timer & time tracking'),
            p.focusEnabled,
            (v) => store.setPrefs((x) => x.focusEnabled = v),
            description: tr(
              'A pomodoro timer that logs focused time against tasks.',
            ),
          ),
          if (p.focusEnabled) ...[
            _Toggle(
              tr('Chime'),
              p.focusSound,
              (v) => store.setPrefs((x) => x.focusSound = v),
              description: tr('Play a sound when a focus phase ends'),
            ),
            for (final (label, get, set)
                in <(String, num, void Function(Preferences, num))>[
                  (
                    tr('Focus length (min)'),
                    p.pomodoroWorkMin,
                    (x, v) => x.pomodoroWorkMin = v,
                  ),
                  (
                    tr('Short break (min)'),
                    p.pomodoroShortBreakMin,
                    (x, v) => x.pomodoroShortBreakMin = v,
                  ),
                  (
                    tr('Long break (min)'),
                    p.pomodoroLongBreakMin,
                    (x, v) => x.pomodoroLongBreakMin = v,
                  ),
                  (
                    tr('Long break every (focus sessions)'),
                    p.pomodoroLongBreakEvery,
                    (x, v) => x.pomodoroLongBreakEvery = v.toInt(),
                  ),
                ])
              _Row(
                label,
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconBtn(
                      icon: Icons.remove,
                      tooltip: tr('Less: {{name}}', {'name': label}),
                      onTap: get > 1
                          ? () => store.setPrefs((x) => set(x, get - 1))
                          : null,
                    ),
                    SizedBox(
                      width: 36,
                      child: Text('$get', textAlign: TextAlign.center),
                    ),
                    IconBtn(
                      icon: Icons.add,
                      tooltip: tr('More: {{name}}', {'name': label}),
                      onTap: get < 180
                          ? () => store.setPrefs((x) => set(x, get + 1))
                          : null,
                    ),
                  ],
                ),
              ),
          ],
          _Toggle(
            tr('Countdowns'),
            p.countdownsEnabled,
            (v) => store.setPrefs((x) => x.countdownsEnabled = v),
            description: tr(
              'Live countdowns to motivational moments (weekend, month/year end).',
            ),
          ),
        ]);
      case SettingsSection.labels:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Card([
              if (store.labels.isEmpty)
                Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    tr('No labels yet. Type @name in quick add to make one.'),
                  ),
                ),
              for (final l in store.labels) _LabelRow(label: l),
            ]),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () async {
                  final name = await promptText(
                    context,
                    title: tr('New label'),
                    hint: tr('Label name'),
                    action: tr('Add'),
                  );
                  if (name != null && name.trim().isNotEmpty) {
                    store.addLabel(name.trim());
                  }
                },
                icon: const Icon(Icons.add, size: 18),
                label: Text(tr('New label')),
              ),
            ),
          ],
        );
      case SettingsSection.data:
        return _Card([
          // DT-5 (web): whether the browser keeps the data.
          if (storageEvictable)
            StorageRow(
              build: (label, control, description) =>
                  _Row(label, control, description: description),
            ),
          _Row(
            tr('Export'),
            OutlinedButton(
              key: const ValueKey('export'),
              onPressed: () => _export(context),
              child: Text(tr('Export…')),
            ),
            description: tr(
              'Everything as one .json file, readable by Atlas Todo on any device. It is not encrypted.',
            ),
          ),
          _Row(
            tr('Import'),
            OutlinedButton(
              key: const ValueKey('import'),
              onPressed: () => _import(context),
              child: Text(tr('Import…')),
            ),
            description: tr(
              'Merges an export in: its version of each item wins, nothing else is deleted. Undo reverts it.',
            ),
          ),
          // IM-1/IM-2
          _Row(
            tr('From another app'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  key: const ValueKey('import-todoist'),
                  onPressed: () =>
                      importFromOtherApp(context, ImportSource.todoist),
                  child: const Text('Todoist…'),
                ),
                OutlinedButton(
                  key: const ValueKey('import-ticktick'),
                  onPressed: () =>
                      importFromOtherApp(context, ImportSource.ticktick),
                  child: const Text('TickTick…'),
                ),
              ],
            ),
            description: tr(
              'A Todoist project CSV or backup zip, or a TickTick CSV backup.',
            ),
          ),
          // SE-7b: samples are for development only, never in a released app.
          if (kDebugMode)
            _Row(
              tr('Demo data'),
              OutlinedButton(
                onPressed: () async {
                  if (await confirm(
                    context,
                    title: tr('Restore demo data?'),
                    message: tr(
                      'This replaces everything with the demo projects, tasks and habits.',
                    ),
                    action: tr('Restore'),
                  )) {
                    store.resetDemo();
                  }
                },
                child: Text(tr('Restore')),
              ),
            ),
          _Row(
            tr('Start empty'),
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: c.danger),
              onPressed: () => _deleteAll(context),
              child: Text(tr('Delete all')),
            ),
          ),
        ]);
      case SettingsSection.admin:
        final a = AccountScope.maybeOf(context);
        if (a == null || !a.isAdmin) return const SizedBox.shrink();
        return AdminPanel(request: a.adminRequest, server: a.server);
      case SettingsSection.about:
        return _Card([
          _Row(
            'Atlas Todo',
            const SizedBox(),
            description: tr(
              'Local-first: your data stays on this device unless you sign in to sync.',
            ),
          ),
          // SE-8: the running build's version, to tell which build a device or server runs.
          _Row(tr('Version'), const AppVersion()),
          // N-10: no keyboard hints on phones.
          if (!isPhone(context))
            _Row(
              tr('Keyboard shortcuts'),
              OutlinedButton(
                onPressed: () => showShortcutsHelp(context),
                child: Text(tr('Show')),
              ),
            ),
          // OB-3
          _Row(
            tr('Setup wizard'),
            OutlinedButton(
              key: const ValueKey('replay-onboarding'),
              onPressed: () => showOnboarding(context),
              child: Text(tr('Run again')),
            ),
            description: tr(
              'Theme, time, home view and features, step by step.',
            ),
          ),
          _Row(
            tr('Licence'),
            Text('AGPL-3.0-only'),
            description: tr('The source must stay available to users.'),
          ),
          // SE-8b: what the build ships, and where its source is.
          _Row(
            tr('Third-party licences'),
            OutlinedButton(
              key: const ValueKey('show-licences'),
              onPressed: () => showLicensePage(
                context: context,
                applicationName: 'Atlas Todo',
                applicationLegalese: 'AGPL-3.0-only',
              ),
              child: Text(tr('Show')),
            ),
          ),
          _Row(
            tr('Source code'),
            OutlinedButton(
              key: const ValueKey('copy-source-url'),
              onPressed: () async {
                await Clipboard.setData(const ClipboardData(text: sourceUrl));
                if (context.mounted) toast(context, tr('Link copied'));
              },
              child: Text(tr('Copy')),
            ),
            description: sourceUrl,
          ),
        ]);
    }
  }

  /// DT-1/DT-2: the export, after the account password when signed in (the file is plaintext).
  /// DT-1: true once the export is saved (or shown for copying where there is no save dialog).
  Future<bool> _export(BuildContext context) async {
    final store = context.readStore;
    final account = AccountScope.maybeOf(context);
    if (account != null && account.signedIn) {
      final ok = await _checkPassword(context, account);
      if (!ok || !context.mounted) return false;
    }
    final json = serializeBundle(exportBundle(store));
    final name = bundleFilename(store.now);
    if (await fileIo.saveText(name, json)) {
      if (context.mounted) {
        toast(context, tr('Exported to {{name}}', {'name': name}));
      }
      return true;
    }
    if (!context.mounted) return false;
    final copied = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const ValueKey('export-dialog'),
        title: Text(tr('Export')),
        content: SizedBox(
          width: 560,
          height: 360,
          child: SingleChildScrollView(
            child: SelectableText(
              json,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Close')),
          ),
          FilledButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: json));
              Navigator.pop(ctx, true);
              toast(context, tr('Copied the export to the clipboard'));
            },
            icon: const Icon(Icons.copy, size: 18),
            label: Text(tr('Copy')),
          ),
        ],
      ),
    );
    return copied ?? false;
  }

  Future<bool> _checkPassword(
    BuildContext context,
    AccountController account,
  ) async {
    while (true) {
      if (!context.mounted) return false;
      final pw = await promptText(
        context,
        title: tr('Confirm your password'),
        hint: tr('Account password'),
        action: tr('Export'),
        obscure: true,
      );
      if (pw == null || pw.isEmpty || !context.mounted) return false;
      try {
        if (await account.verifyPassword(pw)) return true;
        if (context.mounted) toast(context, tr('That password is not right'));
      } on Object {
        if (context.mounted) {
          toast(
            context,
            tr('Could not check your password. Try again when online.'),
          );
        }
        return false;
      }
    }
  }

  /// DT-4: Delete all, behind what it deletes and where, an export first and typing DELETE.
  Future<void> _deleteAll(BuildContext context) async {
    final store = context.readStore;
    final account = AccountScope.maybeOf(context);
    final everywhere = account != null && account.signedIn;
    final choice = await showDialog<bool>(
      context: context,
      builder: (_) => _DeleteAllDialog(
        tasks: store.tasks.length,
        projects: store.projects.length,
        habits: store.habits.length,
        everywhere: everywhere,
      ),
    );
    if (choice == null || !context.mounted) return;
    if (choice && !await _export(context)) {
      if (context.mounted) {
        toast(context, tr('Nothing was deleted: the export was not saved'));
      }
      return;
    }
    await store.clearAll();
    if (!context.mounted) return;
    toast(
      context,
      tr('Deleted everything'),
      action: tr('Undo'),
      onAction: store.undo,
    );
  }

  /// DT-3: a file (or pasted text where files cannot be opened), merged in with Undo.
  Future<void> _import(BuildContext context) async {
    final store = context.readStore;
    String? text;
    try {
      text = await fileIo.openText();
    } on UnsupportedError {
      if (!context.mounted) return;
      final ctrl = TextEditingController();
      text = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Import')),
          content: SizedBox(
            width: 560,
            child: TextField(
              key: const ValueKey('import-text'),
              controller: ctrl,
              maxLines: 12,
              decoration: InputDecoration(
                hintText: tr('Paste an Atlas export here'),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: Text(tr('Import')),
            ),
          ],
        ),
      );
      ctrl.dispose();
    }
    if (text == null || text.trim().isEmpty || !context.mounted) return;
    try {
      final n = importBundle(store, parseBundle(text));
      toast(
        context,
        trn('Imported {{count}} item', 'Imported {{count}} items', n),
        action: n > 0 ? tr('Undo') : null,
        onAction: n > 0 ? () => store.undo() : null,
      );
    } on BundleError catch (e) {
      toast(context, e.message);
    }
  }
}

class _LabelRow extends StatelessWidget {
  const _LabelRow({required this.label});
  final Label label;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final count = store.liveTasks
        .where((t) => !t.isCompleted && t.labelIds.contains(label.id))
        .length;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: [
          // HV-1: a round hover for the round dot.
          Tooltip(
            message: tr('Colour'),
            child: Builder(
              builder: (ctx) => InkWell(
                customBorder: const CircleBorder(),
                onTap: () async {
                  final col = await showMenuBelow<String>(ctx, [
                    PopupMenuItem(
                      enabled: false,
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final col in projectColors)
                            GestureDetector(
                              onTap: () => Navigator.of(
                                ctx,
                                rootNavigator: true,
                              ).pop(col),
                              child: Dot(hex(col), size: 22),
                            ),
                        ],
                      ),
                    ),
                  ]);
                  if (col == null) return;
                  label.color = col;
                  store.changed();
                },
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Dot(hex(label.color), size: 12),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(label.name, style: const TextStyle(fontSize: 15)),
          ),
          Text('$count', style: TextStyle(color: c.faint)),
          IconBtn(
            icon: Icons.edit_outlined,
            size: 18,
            tooltip: tr('Rename'),
            onTap: () async {
              final name = await promptText(
                context,
                title: tr('Rename label'),
                initial: label.name,
              );
              if (name != null && name.trim().isNotEmpty) {
                label.name = name.trim();
                store.changed();
              }
            },
          ),
          IconBtn(
            icon: Icons.delete_outline,
            size: 18,
            color: c.danger,
            tooltip: tr('Delete'),
            onTap: () async {
              if (await confirm(
                context,
                title: tr('Delete “{{name}}”?', {'name': label.name}),
                message: trn(
                  'It is removed from {{count}} open task.',
                  'It is removed from {{count}} open tasks.',
                  count,
                ),
              )) {
                store.deleteLabel(label);
              }
            },
          ),
        ],
      ),
    );
  }
}

/// TZ-1: a searchable list of IANA zones, with "Follow the device" first. '' means the device.
Future<String?> pickTimeZone(
  BuildContext context, {
  required String current,
  String? device,
}) => openOnce(context, 'pick-zone', () {
  final all = allZoneNames();
  final now = DateTime.now().millisecondsSinceEpoch;
  var query = '';
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final q = query.toLowerCase().replaceAll(' ', '_');
        final shown = q.isEmpty
            ? all
            : all.where((z) => z.toLowerCase().contains(q)).toList();
        return Dialog(
          key: const ValueKey('timezone-picker'),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420, maxHeight: 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: TextField(
                    key: const ValueKey('timezone-search'),
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText: tr('Search time zones'),
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (v) => setState(() => query = v),
                  ),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      if (q.isEmpty)
                        ListTile(
                          title: Text(
                            device == null
                                ? tr('Follow the device')
                                : tr('Follow the device ({{zone}})', {
                                    'zone': device,
                                  }),
                          ),
                          selected: current.isEmpty,
                          onTap: () => Navigator.pop(ctx, ''),
                        ),
                      for (final z in shown.take(200))
                        ListTile(
                          dense: true,
                          title: Text(z.replaceAll('_', ' ')),
                          trailing: Text(formatOffset(zoneByName(z), now)),
                          selected: z == current,
                          onTap: () => Navigator.pop(ctx, z),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
});

/// SE-8: the running build's version and build number ("0.2.0-rc.3 (2000203)").
/// SE-8b: where the app's source is.
const sourceUrl = 'https://github.com/atlastodo/atlas-todo';

class AppVersion extends StatelessWidget {
  const AppVersion({super.key});

  static final Future<PackageInfo> _info = PackageInfo.fromPlatform();

  @override
  Widget build(BuildContext context) => FutureBuilder<PackageInfo>(
    future: _info,
    builder: (context, snap) {
      final i = snap.data;
      return SelectableText(
        key: const ValueKey('app-version'),
        i == null ? '…' : '${i.version} (${i.buildNumber})',
      );
    },
  );
}

/// DT-4: what Delete all removes and where; pops true (export first), false (no export) or null.
class _DeleteAllDialog extends StatefulWidget {
  const _DeleteAllDialog({
    required this.tasks,
    required this.projects,
    required this.habits,
    required this.everywhere,
  });
  final int tasks, projects, habits;
  final bool everywhere;

  @override
  State<_DeleteAllDialog> createState() => _DeleteAllDialogState();
}

class _DeleteAllDialogState extends State<_DeleteAllDialog> {
  final _typed = TextEditingController();
  var _exportFirst = true;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final armed = _typed.text.trim() == 'DELETE';
    final counts = {
      'tasks': trn('{{count}} task', '{{count}} tasks', widget.tasks),
      'projects': trn(
        '{{count}} project',
        '{{count}} projects',
        widget.projects,
      ),
      'habits': trn('{{count}} habit', '{{count}} habits', widget.habits),
    };
    return AlertDialog(
      key: const ValueKey('delete-all-dialog'),
      title: Text(tr('Delete everything?')),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.everywhere
                  ? tr(
                      '{{tasks}}, {{projects}} and {{habits}} are deleted on every device signed in to your account, and on the server, through sync.',
                      counts,
                    )
                  : tr(
                      '{{tasks}}, {{projects}} and {{habits}} are deleted on this device.',
                      counts,
                    ),
            ),
            const SizedBox(height: 12),
            CheckboxListTile(
              key: const ValueKey('delete-all-export'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _exportFirst,
              onChanged: (v) => setState(() => _exportFirst = v ?? true),
              title: Text(tr('Save an export first')),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('delete-all-confirm'),
              controller: _typed,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: tr('Type DELETE to confirm'),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Cancel')),
        ),
        FilledButton(
          key: const ValueKey('delete-all-go'),
          style: FilledButton.styleFrom(backgroundColor: c.danger),
          onPressed: armed ? () => Navigator.pop(context, _exportFirst) : null,
          child: Text(tr('Delete all')),
        ),
      ],
    );
  }
}
