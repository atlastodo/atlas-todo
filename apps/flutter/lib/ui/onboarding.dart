// OB-1…3: the setup wizard (after OnboardingModal.tsx): welcome, an account (when signed out),
// appearance, time and home view, features, and a first task. It opens by itself on a first run
// and again from Settings → About.

import 'widgets/sheet.dart' show openOnce;

import 'package:material_ui/material_ui.dart';

import '../data/store.dart';
import '../sync/account_controller.dart';
import 'screens/account.dart';
import 'theme.dart';
import 'widgets/common.dart';
import 'widgets/reminders.dart' show maybeShowPermissionsSheet;
import '../core/format.dart' show capFirst, weekdaysLongSun0;
import '../core/strings.dart';

enum OnboardingStep {
  welcome,
  account,
  auth,
  appearance,
  defaults,
  features,
  ready,
}

Future<void> showOnboarding(BuildContext context) => openOnce(
  context,
  'onboarding',
  () => showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    pageBuilder: (_, _, _) => const OnboardingWizard(),
  ),
);

class OnboardingWizard extends StatefulWidget {
  const OnboardingWizard({super.key});
  @override
  State<OnboardingWizard> createState() => _OnboardingWizardState();
}

class _OnboardingWizardState extends State<OnboardingWizard> {
  late final List<OnboardingStep> _steps;
  int _i = 0;
  final _firstTask = TextEditingController();
  AccountController? _account;
  bool _wasSignedIn = false;
  bool _initialized = false;
  bool _createAccount = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _account = AccountScope.maybeOf(context);
    _wasSignedIn = _account?.signedIn ?? false;
    final local = _account != null && !_wasSignedIn;
    _steps = [
      OnboardingStep.welcome,
      if (local) ...[OnboardingStep.account, OnboardingStep.auth],
      OnboardingStep.appearance,
      OnboardingStep.defaults,
      OnboardingStep.features,
      OnboardingStep.ready,
    ];
    _account?.addListener(_accountChanged);
  }

  @override
  void dispose() {
    _account?.removeListener(_accountChanged);
    _firstTask.dispose();
    super.dispose();
  }

  // Signed in from the account step: an account that already existed brings its own settings, so
  // the wizard is done (OB-2); a new one carries on with them.
  void _accountChanged() {
    final now = _account?.signedIn ?? false;
    if (now && !_wasSignedIn && _step == OnboardingStep.auth) {
      if (_account!.joinedExisting) {
        _wasSignedIn = now;
        _finish(skipped: true);
        return;
      }
      _goTo(OnboardingStep.appearance);
    }
    _wasSignedIn = now;
  }

  OnboardingStep get _step => _steps[_i];
  void _goTo(OnboardingStep s) => setState(() => _i = _steps.indexOf(s));

  void _back() {
    if (_step == OnboardingStep.auth ||
        (_step == OnboardingStep.appearance &&
            _steps.contains(OnboardingStep.auth))) {
      _goTo(OnboardingStep.account);
    } else if (_i > 0) {
      setState(() => _i--);
    }
  }

  void _finish({bool skipped = false}) {
    final store = context.readStore;
    final title = _firstTask.text.trim();
    if (!skipped && title.isNotEmpty) store.addFromQuickAdd(title);
    store.setPrefs((x) => x.onboardingCompleted = true);
    final service = store.reminderService;
    final nav = Navigator.of(context);
    final outer = nav.context;
    nav.pop();
    // A phone asks for what reminders need once the wizard is gone.
    if (!skipped &&
        store.prefs.remindersEnabled &&
        service != null &&
        outer.mounted) {
      maybeShowPermissionsSheet(outer, service.notifier);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final last = _i == _steps.length - 1;
    final narrow = MediaQuery.sizeOf(context).width < 640;
    final card = Material(
      color: c.raised,
      borderRadius: BorderRadius.circular(narrow ? 0 : 20),
      clipBehavior: Clip.antiAlias,
      child: Column(
        key: const ValueKey('onboarding'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 0),
            child: Row(
              children: [
                // OB-4: the dots wrap, and the buttons below share the width, so nothing
                // overflows a narrow phone or large text.
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (var k = 0; k < _steps.length; k++)
                        Container(
                          width: k == _i ? 22 : 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: k <= _i ? c.accent : c.border,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                    ],
                  ),
                ),
                if (!last)
                  Flexible(
                    child: TextButton(
                      key: const ValueKey('onboarding-skip'),
                      onPressed: () => _finish(skipped: true),
                      child: Text(tr('Skip setup'), textAlign: TextAlign.end),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(28, 20, 28, 20),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: KeyedSubtree(
                  key: ValueKey(_step),
                  child: _body(context),
                ),
              ),
            ),
          ),
          if (_step != OnboardingStep.account && _step != OnboardingStep.auth ||
              _i == 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Row(
                children: [
                  if (_i > 0)
                    TextButton(onPressed: _back, child: Text(tr('Back'))),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: FilledButton(
                        key: const ValueKey('onboarding-next'),
                        onPressed: last ? _finish : () => setState(() => _i++),
                        child: Text(
                          last ? tr('Start using Atlas Todo') : tr('Continue'),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Row(
                children: [
                  TextButton(onPressed: _back, child: Text(tr('Back'))),
                ],
              ),
            ),
        ],
      ),
    );
    // OB-4: the keyboard pushes the card up instead of covering its buttons.
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Center(
          child: narrow
              ? card
              : ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: 620,
                    maxHeight: 700,
                  ),
                  child: card,
                ),
        ),
      ),
    );
  }

  Widget _title(String t, String sub) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        t,
        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 6),
      Text(sub, style: TextStyle(color: context.c.muted)),
      const SizedBox(height: 20),
    ],
  );

  Widget _choices<T>(
    String label,
    T value,
    Map<T, String> options,
    ValueChanged<T> set, {
    Key? key,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Caps(label, color: context.c.faint),
        const SizedBox(height: 8),
        Wrap(
          key: key,
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final e in options.entries)
              ChoiceChip(
                label: Text(e.value),
                selected: e.key == value,
                onSelected: (_) => set(e.key),
              ),
          ],
        ),
      ],
    ),
  );

  Widget _body(BuildContext context) {
    final store = context.store;
    final p = store.prefs;
    final c = context.c;
    switch (_step) {
      case OnboardingStep.welcome:
        Widget value(IconData icon, String t, String d) => Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: c.accent),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(d, style: TextStyle(color: c.muted)),
                  ],
                ),
              ),
            ],
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _title(
              tr('Welcome to Atlas Todo'),
              tr('Your private, local-first productivity workspace.'),
            ),
            value(
              Icons.bolt,
              tr('Local-first speed'),
              tr(
                'Your tasks live on your device. Edits are instant, with no waiting on the network.',
              ),
            ),
            value(
              Icons.lock_outline,
              tr('Zero-knowledge privacy'),
              tr(
                'End-to-end encrypted with your own key. Nobody, not even the server, can read your tasks.',
              ),
            ),
            value(
              Icons.sync,
              tr('Sync & offline ready'),
              tr(
                'Changes come together across your devices without conflicts or lost data.',
              ),
            ),
          ],
        );
      case OnboardingStep.account:
        Widget option(
          Key key,
          IconData icon,
          String t,
          String d,
          VoidCallback onTap,
        ) => Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            key: key,
            leading: Icon(icon),
            title: Text(t),
            subtitle: Text(d),
            onTap: onTap,
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _title(
              tr('Keep your tasks in sync?'),
              tr(
                'An account syncs, end-to-end encrypted, across your devices. You can add one later in Settings.',
              ),
            ),
            option(
              const ValueKey('onboarding-create'),
              Icons.person_add_alt,
              tr('Create an account'),
              tr('Sync and back up, end-to-end encrypted.'),
              () {
                _createAccount = true;
                _goTo(OnboardingStep.auth);
              },
            ),
            option(
              const ValueKey('onboarding-signin'),
              Icons.login,
              tr('Sign in'),
              tr('Use an account you already have.'),
              () {
                _createAccount = false;
                _goTo(OnboardingStep.auth);
              },
            ),
            option(
              const ValueKey('onboarding-local'),
              Icons.smartphone,
              tr('Use this device only'),
              tr('Everything stays here. Nothing leaves this device.'),
              () => _goTo(OnboardingStep.appearance),
            ),
          ],
        );
      case OnboardingStep.auth:
        return AccountSection(initialCreate: _createAccount);
      case OnboardingStep.appearance:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _title(
              tr('Make it yours'),
              tr('Choose a theme and an accent colour.'),
            ),
            _choices(
              tr('Theme'),
              p.themeMode,
              {
                ThemeMode.system: tr('System'),
                ThemeMode.light: tr('Light'),
                ThemeMode.dark: tr('Dark'),
              },
              (v) => store.setPrefs((x) => x.themeMode = v),
              key: const ValueKey('onboarding-theme'),
            ),
            Caps(tr('Accent colour'), color: c.faint),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final a in accents.keys)
                  ColorSwatchButton(
                    key: ValueKey('onboarding-accent-$a'),
                    color: hex(accents[a]![500]!),
                    name: colorName(a),
                    selected: a == p.accent,
                    size: 32,
                    onTap: () => store.setPrefs((x) => x.accent = a),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            Caps(tr('Live preview'), color: c.faint),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                border: Border.all(color: c.border),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(Icons.radio_button_unchecked, color: c.accent),
                  const SizedBox(width: 10),
                  Expanded(child: Text(tr('Review quarterly goals'))),
                  Flexible(
                    child: Text(
                      '# ${tr('Personal')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: c.accentText, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      case OnboardingStep.defaults:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _title(
              tr('Time & home view'),
              tr('How your calendar, clock and first screen behave.'),
            ),
            _choices(
              tr('Home view'),
              p.defaultView,
              {
                'today': tr('Today'),
                'upcoming': tr('Upcoming'),
                'inbox': tr('Inbox'),
                'last': tr('Last visited'),
              },
              (v) => store.setPrefs((x) => x.defaultView = v),
              key: const ValueKey('onboarding-home'),
            ),
            _choices(tr('Week starts on'), p.weekStartsOn, {
              1: capFirst(weekdaysLongSun0[1]),
              0: capFirst(weekdaysLongSun0[0]),
              6: capFirst(weekdaysLongSun0[6]),
            }, (v) => store.setPrefs((x) => x.weekStartsOn = v)),
            _choices(tr('Time format'), p.timeFormat, {
              '24h': tr('24-hour'),
              '12h': tr('12-hour'),
              'auto': tr('Automatic'),
            }, (v) => store.setPrefs((x) => x.timeFormat = v)),
            _choices(tr('Date format'), p.dateFormat, {
              'auto': tr('Automatic'),
              'short': tr('Short'),
              'medium': tr('Medium'),
              'long': tr('Long'),
            }, (v) => store.setPrefs((x) => x.dateFormat = v)),
          ],
        );
      case OnboardingStep.features:
        Widget toggle(
          String key,
          String t,
          String d,
          bool v,
          void Function(Preferences, bool) set,
        ) => SwitchListTile(
          key: ValueKey('onboarding-feature-$key'),
          contentPadding: EdgeInsets.zero,
          title: Text(t),
          subtitle: Text(d),
          value: v,
          onChanged: (on) => store.setPrefs((x) => set(x, on)),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _title(
              tr('Pick your tools'),
              tr(
                'Turn on what fits how you work. You can change these any time in Settings.',
              ),
            ),
            toggle(
              'focus',
              tr('Focus timer (Pomodoro)'),
              tr('Timed work intervals and breaks.'),
              p.focusEnabled,
              (x, v) => x.focusEnabled = v,
            ),
            toggle(
              'habits',
              tr('Habits & streaks'),
              tr('Daily and weekly routines with streaks.'),
              p.habitsEnabled,
              (x, v) => x.habitsEnabled = v,
            ),
            toggle(
              'countdowns',
              tr('Countdowns'),
              tr('Days left until the dates that matter.'),
              p.countdownsEnabled,
              (x, v) => x.countdownsEnabled = v,
            ),
            toggle(
              'stats',
              tr('Productivity stats'),
              tr('Completion trends over time.'),
              p.statsEnabled,
              (x, v) => x.statsEnabled = v,
            ),
            toggle(
              'smartdates',
              tr('Smart dates'),
              tr('Type "tomorrow" or "friday 2pm" to set a due date.'),
              p.smartDates,
              (x, v) => x.smartDates = v,
            ),
            toggle(
              'reminders',
              tr('Reminders & notifications'),
              tr('Get notified when tasks are due.'),
              p.remindersEnabled,
              (x, v) => x.remindersEnabled = v,
            ),
          ],
        );
      case OnboardingStep.ready:
        final view =
            {
              'today': tr('Today'),
              'upcoming': tr('Upcoming'),
              'inbox': tr('Inbox'),
              'last': tr('the last view visited'),
            }[p.defaultView] ??
            tr('Today');
        final theme = {
          ThemeMode.system: tr('system'),
          ThemeMode.light: tr('light'),
          ThemeMode.dark: tr('dark'),
        }[p.themeMode];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _title(
              tr('You’re all set!'),
              tr(
                'Atlas Todo opens on {{view}}, with the {{theme}} theme and {{accent}} accent.',
                {'view': view, 'theme': theme, 'accent': colorName(p.accent)},
              ),
            ),
            Caps(tr('Add your first task (optional)'), color: c.faint),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('onboarding-first-task'),
              controller: _firstTask,
              decoration: InputDecoration(
                hintText: tr('e.g. Set up my weekly priorities'),
              ),
              onSubmitted: (_) => _finish(),
            ),
          ],
        );
    }
  }
}
