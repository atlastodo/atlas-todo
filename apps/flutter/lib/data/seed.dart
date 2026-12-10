// Demo data, modelled on the original app's README screenshots (scripts/screenshots.mjs).

import 'dart:math';

import '../core/habits.dart';
import '../core/zoned_time.dart';
import 'models.dart';
import 'store.dart';

void seedDemo(AppStore s) {
  final now = s.now;
  int day(int offset, [int? hour, int minute = 0]) {
    final d = addDays(now, offset);
    if (hour == null) return endOfDay(d);
    final p = zonedParts(d);
    return makeInstant(p.year, p.month, p.day, hour, minute, 0);
  }

  Label label(String name, String color) {
    final l = Label(id: s.newId(), name: name, color: color);
    s.labels.add(l);
    return l;
  }

  final design = label('design', '#6366f1');
  final mobile = label('mobile', '#3b82f6');
  final errand = label('errand', '#f59e0b');
  final reading = label('reading', '#10b981');

  final web = s.addProject('Website relaunch', color: '#6366f1');
  s.prefs.favorites['project:${web.id}'] = true;
  final home = s.addProject('Home', color: '#3b82f6');
  final books = s.addProject('Reading list', color: '#06b6d4');

  final designS = s.addSection(web.id, 'Design');
  final build = s.addSection(web.id, 'Build');
  final launch = s.addSection(web.id, 'Launch');

  Task t(
    String title, {
    Project? p,
    Section? sec,
    Task? parent,
    int prio = 4,
    int? due,
    String? rec,
    List<Label> labels = const [],
    String notes = '',
  }) => s.addTask(
    title: title,
    projectId: p?.id ?? parent?.projectId,
    sectionId: sec?.id ?? parent?.sectionId,
    parentId: parent?.id,
    priority: prio,
    dueAt: due,
    recurrence: rec,
    labelIds: [for (final l in labels) l.id],
    notes: notes,
    notify: false,
  );

  t(
    'Finalize the color palette',
    p: web,
    sec: designS,
    prio: 1,
    due: day(0, 20),
  );
  t('Hero illustration', p: web, sec: designS, due: day(3));
  final review = t(
    'Review mobile mockups with the team',
    p: web,
    sec: designS,
    prio: 1,
    due: day(1, 14),
    labels: [design, mobile],
    notes: 'Walk through the new onboarding and checkout flows. Collect feedback in the design doc before Friday.',
  );
  t('Onboarding screens', parent: review);
  t('Checkout flow', parent: review);
  t('Dark mode variants', parent: review);

  t('Set up the staging server', p: web, sec: build, prio: 1, due: day(0, 21));
  t('Migrate blog posts', p: web, sec: build, due: day(1));
  t('Accessibility audit', p: web, sec: build, due: day(1), rec: 'FREQ=WEEKLY');
  t('Image CDN and caching', p: web, sec: build, prio: 3, due: day(4));

  t('Write the announcement post', p: web, sec: launch, due: day(6));
  t('Schedule the newsletter', p: web, sec: launch, prio: 2, due: day(7));
  t('Update social profiles', p: web, sec: launch);

  t('Book a dentist appointment', p: home, due: day(1, 9));
  t('Fix the leaking tap', p: home, due: day(2), labels: [errand]);
  t(
    'Pay the electricity bill',
    p: home,
    prio: 2,
    due: day(0),
    labels: [errand],
    rec: 'FREQ=MONTHLY',
  );
  t('Water the plants', p: home, due: day(0), rec: 'FREQ=DAILY;INTERVAL=3');
  t(
    'Overdue: return library books',
    p: home,
    prio: 3,
    due: day(-2),
    labels: [errand],
  );

  t('The Left Hand of Darkness', p: books, labels: [reading]);
  t('Piranesi', p: books, labels: [reading]);
  t(
    'Thinking in Systems',
    p: books,
    labels: [reading],
    notes: 'Donella Meadows. Recommended by Sofie.',
  );

  t('Call the bank about the card', prio: 2);
  t('Plan the summer trip', due: day(10));

  // History for the Stats screen: completed tasks over the past three weeks.
  final rng = Random(7);
  const done = [
    'Sketch wireframes',
    'Inbox zero',
    'Reply to Jonas',
    'Weekly review',
    'Fix nav overflow',
    'Update deps',
    'Laundry',
    'Groceries',
    'Expense report',
    'Read chapter 3',
    'Clean the desk',
    'Book train tickets',
  ];
  for (var d = 20; d >= 1; d--) {
    final n = [1, 2, 3, 4][(d * 7) % 4];
    for (var i = 0; i < n; i++) {
      final at = day(-d, 9 + rng.nextInt(9), rng.nextInt(60));
      final task = t(
        done[rng.nextInt(done.length)],
        p: [null, web, home][rng.nextInt(3)],
      );
      task
        ..isCompleted = true
        ..completedAt = at;
    }
  }

  // Filters.
  s.filters.addAll([
    SavedFilter(
      id: s.newId(),
      name: 'Urgent',
      query: 'p1 | overdue',
      color: '#ef4444',
    ),
    SavedFilter(
      id: s.newId(),
      name: 'Design this week',
      query: '@design & due:week',
      color: '#6366f1',
    ),
    SavedFilter(
      id: s.newId(),
      name: 'Errands',
      query: '@errand & !due:none',
      color: '#f59e0b',
    ),
  ]);

  // Habits with a few weeks of check-ins.
  final created = now - 40 * dayMs;
  Habit habit(
    String name,
    String color, {
    HabitGoal goal = HabitGoal.daily,
    List<int> days = const [],
    int target = 1,
  }) {
    final h = Habit(
      id: s.newId(),
      name: name,
      color: color,
      goal: goal,
      days: days,
      target: target,
      createdAt: created,
      sortOrder: s.habits.length + 1.0,
    );
    s.habits.add(h);
    return h;
  }

  final meditate = habit('Meditate', '#6366f1');
  final read = habit('Read 20 pages', '#3b82f6');
  final water = habit('Drink water', '#06b6d4');
  final walk = habit(
    'Evening walk',
    '#10b981',
    goal: HabitGoal.weekly,
    target: 3,
  );
  // A routine (H-10): one streak across its members, and steps on a card.
  final skincare = Habit(
    id: s.newId(),
    name: 'Skincare',
    color: '#ec4899',
    kind: HabitKind.group,
    createdAt: created,
    sortOrder: s.habits.length + 1.0,
  );
  s.habits.add(skincare);
  final morning = habit('Morning skincare', '#ec4899')
    ..parentId = skincare.id
    ..steps = ['Cleanse', 'Vitamin C', 'Sunscreen'];
  final evening = habit('Evening skincare', '#a855f7')
    ..parentId = skincare.id
    ..steps = ['Cleanse', 'Moisturize'];
  final today = s.todayKey;
  for (var d = 30; d >= 1; d--) {
    final key = shiftDateKey(today, -d);
    void check(Habit h) =>
        s.checkins.add(HabitCheckin(habitId: h.id, date: key));
    if (d != 4 && d != 12) check(meditate);
    if (d % 3 != 0) check(read);
    check(water);
    if (d % 2 == 0) check(walk);
    check(morning);
    if (d != 9) check(evening);
  }
  s.checkins.add(HabitCheckin(habitId: water.id, date: today));
}
