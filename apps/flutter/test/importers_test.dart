// Ported from todo-core's importTodoist.test.ts and importTicktick.test.ts.

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:atlas/core/iana_zone.dart';
import 'package:atlas/core/importers.dart';
import 'package:atlas/core/quick_add.dart';
import 'package:atlas/core/zoned_time.dart';
import 'package:atlas/data/store.dart';
import 'package:atlas/data/transfer.dart';
import 'package:atlas/ui/file_io.dart';
import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

class PickFile extends FileIo {
  ({String name, List<int> bytes})? next;
  @override
  Future<({String name, List<int> bytes})?> openBytes(
    List<String> extensions,
    String label,
  ) async => next;
}

final cph = zoneByName('Europe/Copenhagen');
TimeZoneRules? named(String n) => isValidZoneName(n) ? zoneByName(n) : null;
final now = DateTime.utc(2026, 10, 12, 10).millisecondsSinceEpoch;
int at(int y, int m, int d, int h, int mi) =>
    makeInstant(y, m - 1, d, h, mi, 0, cph);
int endOf(int y, int m, int d) => endOfDay(at(y, m, d, 12, 0), cph);

const todoistCsv = [
  '﻿TYPE,CONTENT,DESCRIPTION,PRIORITY,INDENT,AUTHOR,RESPONSIBLE,DATE,DATE_LANG,TIMEZONE,DURATION,DURATION_UNIT,DEADLINE,DEADLINE_LANG',
  'meta,view_style=board,,,,,,,,,,,,',
  'task,Buy milk @errands @home,"2 litres, semi-skimmed",1,1,Ann (1),,Oct 14,en,Europe/Copenhagen,,,,',
  'task,Weekly review,,2,1,Ann (1),,every friday at 16:00,en,Europe/Copenhagen,30,minute,,',
  'note,"First comment, with a comma',
  'and a second line",,,,Ann (1),,,,,,,,',
  'note,Second comment,,,,Ann (1),,,,,,,,',
  ',,,,,,,,,,,,,',
  'section,Backlog,,,,,,,,,,,,',
  'task,Parent,,3,1,Ann (1),,,,,,,,',
  'task,Child,,4,2,Ann (1),,,,,,,,',
  'task,Grandchild,,,3,Ann (1),,,,,,,,',
  'task,Second child,,4,2,Ann (1),Bob (2),,,,,,,',
  'task,Sibling,,4,1,Ann (1),,every 3rd friday,en,,1,day,2026-10-30,en',
  'task,Deadline only,,4,1,Ann (1),,,,,,,2026-10-30,en',
  'section,Done soon,,,,,,,,,,,,',
  'task,Mail bob@example.com,,4,1,Ann (1),,2026-10-20T09:30:00,en,,,,,',
];
final csv = todoistCsv.join('\r\n');

ImportResult todoist([
  List<({String name, String text})>? files,
  String user = 'alice',
]) => todoistToBundle(
  files ?? [(name: 'Work.csv', text: csv)],
  userId: user,
  zone: cph,
  zoneByName: named,
  now: now,
);

List<Map<String, Object?>> ents(ImportResult r, String kind) =>
    [...((r.bundle['entities'] as Map)[kind] as List? ?? const [])].cast();
Map<String, Object?> f(Map<String, Object?> e) =>
    e['fields']! as Map<String, Object?>;
Map<String, Map<String, Object?>> byTitle(ImportResult r) => {
  for (final e in ents(r, 'task')) '${f(e)['title']}': e,
};

AppStore newStore() => AppStore(
  QuickAddLexicons.fromJson(
    File('assets/quick_add_lexicons.json').readAsStringSync(),
  ),
)..replaceData({'version': 1});

void main() {
  group('todoist', () {
    test('project name', () {
      expect(todoistProjectName('Work.csv'), 'Work');
      expect(
        todoistProjectName('Home Renovation [2203306141].csv'),
        'Home Renovation',
      );
      expect(todoistProjectName('backup/Side [abc].CSV'), 'Side');
    });
    test('project, board layout, sections, nesting', () {
      final r = todoist();
      expect(
        f(ents(r, 'project').single),
        containsPair('default_view', 'board'),
      );
      expect(f(ents(r, 'project').single)['name'], 'Work');
      final secs = ents(r, 'section');
      expect(
        [
          for (final s in secs) [f(s)['name'], f(s)['sort_order']],
        ],
        [
          ['Backlog', 0],
          ['Done soon', 1],
        ],
      );
      final t = byTitle(r);
      expect(f(t['Buy milk']!)['section_id'], isNull);
      expect(f(t['Grandchild']!)['section_id'], secs[0]['id']);
      expect(f(t['Child']!)['parent_id'], t['Parent']!['id']);
      expect(f(t['Grandchild']!)['parent_id'], t['Child']!['id']);
      expect(f(t['Second child']!)['parent_id'], t['Parent']!['id']);
      expect(f(t['Sibling']!)['parent_id'], isNull);
      expect(r.counts['subtasks'], 3);
    });
    test('priorities, labels, notes and comments', () {
      final r = todoist();
      final t = byTitle(r);
      expect(
        [
          for (final n in [
            'Buy milk',
            'Weekly review',
            'Parent',
            'Child',
            'Grandchild',
          ])
            f(t[n]!)['priority'],
        ],
        [1, 2, 3, 4, 4],
      );
      expect(
        [for (final l in ents(r, 'label')) f(l)['name']],
        ['errands', 'home'],
      );
      expect(f(t['Buy milk']!)['label_ids'], [
        for (final l in ents(r, 'label')) l['id'],
      ]);
      expect(f(t['Mail bob@example.com']!)['label_ids'], isNull);
      expect(f(t['Buy milk']!)['notes'], '2 litres, semi-skimmed');
      final cs = ents(r, 'comment');
      expect(
        [for (final c in cs) f(c)['body']],
        ['First comment, with a comma\nand a second line', 'Second comment'],
      );
      expect(
        cs.every(
          (c) =>
              f(c)['task_id'] == t['Weekly review']!['id'] &&
              f(c)['author_id'] == 'alice',
        ),
        isTrue,
      );
    });
    test('dates, repeats, deadline, warnings, order', () {
      final r = todoist();
      final t = byTitle(r);
      expect(f(t['Buy milk']!)['due_at'], endOf(2026, 10, 14));
      expect(f(t['Mail bob@example.com']!)['due_at'], at(2026, 10, 20, 9, 30));
      expect(
        f(t['Weekly review']!),
        allOf(
          containsPair('recurrence', 'FREQ=WEEKLY;BYDAY=FR'),
          containsPair('due_at', at(2026, 10, 16, 16, 0)),
          containsPair('estimate_min', 30),
        ),
      );
      expect(f(t['Sibling']!)['due_at'], isNull);
      expect(
        r.warnings.any(
          (w) => w.code == 'recurrence' && w.detail == 'every 3rd friday',
        ),
        isTrue,
      );
      expect(f(t['Deadline only']!)['due_at'], endOf(2026, 10, 30));
      expect(
        r.warnings.map((w) => w.code),
        containsAll(['recurrence', 'deadline', 'duration', 'assignee']),
      );
      expect(
        [
          f(t['Buy milk']!)['sort_order'],
          f(t['Weekly review']!)['sort_order'],
          f(t['Child']!)['sort_order'],
        ],
        [0, 1, 1],
      );
    });
    test(
      'inbox, stray notes, loose headers, bad zone and date, not todoist',
      () {
        final inbox = todoist([
          (
            name: 'Inbox [1].csv',
            text: 'TYPE,CONTENT\nsection,Later\ntask,Loose end\n',
          ),
        ]);
        expect([inbox.counts['projects'], inbox.counts['sections']], [0, 0]);
        expect(f(byTitle(inbox)['Loose end']!)['project_id'], isNull);
        final stray = todoist([
          (name: 'P.csv', text: 'TYPE,CONTENT\nnote,About\ntask,Only task\n'),
        ]);
        expect(stray.warnings.map((w) => w.code), contains('projectNote'));
        final loose = byTitle(
          todoist([
            (
              name: 'P.csv',
              text: 'type,extra,content,priority\ntask,x,Short row\ntask,x,Full,1,more\n',
            ),
          ]),
        );
        expect(
          [f(loose['Short row']!)['priority'], f(loose['Full']!)['priority']],
          [4, 1],
        );
        final mars = todoist([
          (
            name: 'Work.csv',
            text: csv.replaceFirst(
              'en,Europe/Copenhagen,,,,',
              'en,Mars/Olympus_Mons,,,,',
            ),
          ),
        ]);
        expect(
          mars.warnings.any(
            (w) => w.code == 'timezone' && w.detail == 'Mars/Olympus_Mons',
          ),
          isTrue,
        );
        expect(f(byTitle(mars)['Buy milk']!)['due_at'], endOf(2026, 10, 14));
        final fr = todoist([
          (
            name: 'Work.csv',
            text: csv.replaceFirst(',Oct 14,', ',le 14 octobre,'),
          ),
        ]);
        expect(f(byTitle(fr)['Buy milk']!)['due_at'], isNull);
        expect(
          () => todoist([(name: 'x.csv', text: 'a,b\n1,2\n')]),
          throwsA(isA<ImportFailure>()),
        );
      },
    );
    test(
      'ids: distinct for duplicates and per user; stable across imports',
      () {
        const same = 'TYPE,CONTENT\ntask,Same\ntask,Same\n';
        final a = ents(todoist([(name: 'P.csv', text: same)]), 'task');
        expect(a[0]['id'], isNot(a[1]['id']));
        expect(
          ents(todoist([(name: 'P.csv', text: same)], 'bob'), 'task')[0]['id'],
          isNot(a[0]['id']),
        );
      },
    );
    test(
      'the bundle imports, with links resolving, and again without duplicating',
      () {
        final s = newStore();
        final r = todoist();
        importBundle(s, r.bundle);
        expect(s.tasks, hasLength(r.counts['tasks']));
        expect(s.comments, hasLength(2));
        final ids = {for (final t in s.tasks) t.id};
        expect(
          s.tasks.every((t) => t.parentId == null || ids.contains(t.parentId)),
          isTrue,
        );
        expect(
          s.tasks.every((t) => t.projectId == s.projects.single.id),
          isTrue,
        );
        importBundle(s, todoist().bundle);
        expect(
          [
            s.tasks.length,
            s.projects.length,
            s.sections.length,
            s.labels.length,
            s.comments.length,
          ],
          [r.counts['tasks'], 1, 2, 2, 2],
        );
      },
    );
    test('backup zips', () {
      final arc = Archive()
        ..addFile(
          ArchiveFile.bytes(
            'Work [111].csv',
            utf8.encode('TYPE,CONTENT,PRIORITY\ntask,Ship it @deploy,1\n'),
          ),
        )
        ..addFile(
          ArchiveFile.bytes(
            'Home [222].csv',
            utf8.encode('TYPE,CONTENT\nsection,Garden\ntask,Mow\n'),
          ),
        )
        ..addFile(ArchiveFile.bytes('readme.txt', utf8.encode('x')))
        ..addFile(
          ArchiveFile.bytes('__MACOSX/._Work [111].csv', utf8.encode('\u0000')),
        );
      final files = readTodoistFiles('backup.zip', ZipEncoder().encode(arc));
      expect(files.map((x) => x.name), ['Home [222].csv', 'Work [111].csv']);
      expect(
        readTodoistFiles(
          'Café.csv',
          utf8.encode('TYPE,CONTENT\ntask,Crème\n'),
        ).single.text,
        contains('Crème'),
      );
      expect(
        () => readTodoistFiles('x.zip', [0x50, 0x4b, 3, 4, 9, 9]),
        throwsA(isA<ImportFailure>()),
      );
    });
  });

  group('parseTodoistDate', () {
    dynamic parse(String raw) {
      final r = parseTodoistDate(raw, now, cph);
      return r == null ? null : [r.dueAt, r.recurrence, r.unsupported];
    }

    final dates = {
      'Oct 14': endOf(2026, 10, 14),
      '14 October': endOf(2026, 10, 14),
      'oct 14, 2027': endOf(2027, 10, 14),
      '2026-10-14': endOf(2026, 10, 14),
      'Oct 1': endOf(2026, 10, 1),
      'Jan 5': endOf(2027, 1, 5),
      'today': endOf(2026, 10, 12),
      'tomorrow at 9am': at(2026, 10, 13, 9, 0),
      'wednesday': endOf(2026, 10, 14),
      'next monday': endOf(2026, 10, 19),
      'Oct 14 at 5:30pm': at(2026, 10, 14, 17, 30),
      '2026-10-14 14:00': at(2026, 10, 14, 14, 0),
      '2026-10-14T14:00:00Z': DateTime.utc(
        2026,
        10,
        14,
        14,
      ).millisecondsSinceEpoch,
    };
    for (final e in dates.entries) {
      test('reads ${e.key}', () => expect(parse(e.key), [e.value, null, null]));
    }
    final repeats = {
      'every day': ('FREQ=DAILY', endOf(2026, 10, 12)),
      'daily': ('FREQ=DAILY', endOf(2026, 10, 12)),
      'every 3 days': ('FREQ=DAILY;INTERVAL=3', endOf(2026, 10, 12)),
      'every! 2 weeks': (
        'FREQ=WEEKLY;INTERVAL=2;MODE=COMPLETION',
        endOf(2026, 10, 12),
      ),
      'every other week': ('FREQ=WEEKLY;INTERVAL=2', endOf(2026, 10, 12)),
      'every weekday': (
        'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR',
        endOf(2026, 10, 12),
      ),
      'every weekend': ('FREQ=WEEKLY;BYDAY=SA,SU', endOf(2026, 10, 17)),
      'every mon, wed and fri': (
        'FREQ=WEEKLY;BYDAY=MO,WE,FR',
        endOf(2026, 10, 12),
      ),
      'every other tuesday': (
        'FREQ=WEEKLY;INTERVAL=2;BYDAY=TU',
        endOf(2026, 10, 13),
      ),
      'every day at 9am': ('FREQ=DAILY', at(2026, 10, 12, 9, 0)),
      'every month': ('FREQ=MONTHLY;BYMONTHDAY=12', endOf(2026, 10, 12)),
      'every 15th': ('FREQ=MONTHLY;BYMONTHDAY=15', endOf(2026, 10, 15)),
      'every 1st': ('FREQ=MONTHLY;BYMONTHDAY=1', endOf(2026, 11, 1)),
      'every 2 months': (
        'FREQ=MONTHLY;INTERVAL=2;BYMONTHDAY=12',
        endOf(2026, 10, 12),
      ),
      'every year': ('FREQ=YEARLY', endOf(2026, 10, 12)),
      'every jan 5': ('FREQ=YEARLY', endOf(2027, 1, 5)),
      'every day starting oct 20': ('FREQ=DAILY', endOf(2026, 10, 20)),
    };
    for (final e in repeats.entries) {
      test(
        'maps ${e.key}',
        () => expect(parse(e.key), [e.value.$2, e.value.$1, null]),
      );
    }
    for (final raw in [
      'every 2nd monday',
      'every last day',
      'every hour',
      'every day until dec 1',
      'every day for 3 weeks',
      'every constructor',
    ]) {
      test(
        'refuses the repeat $raw',
        () => expect(parse(raw), [null, null, 'recurrence']),
      );
    }
    for (final raw in [
      'someday',
      'Feb 30 2026',
      '2026-13-01',
      'Oct 14 at 25:00',
      'constructor 5',
    ]) {
      test(
        'refuses the date $raw',
        () => expect(parse(raw), [null, null, 'date']),
      );
    }
    test('null for no date', () => expect(parse('  '), isNull));
  });

  group('ticktick', () {
    const tt = '''﻿"Date: 2026-08-02+0000"
"Version: 7.2"
"Status:
0 Normal
-1 Abandoned
2 Completed"
"Folder Name","List Name","Title","Kind","Tags","Content","Is Check list","Start Date","Due Date","Reminder","Repeat","Priority","Status","Created Time","Completed Time","Order","Timezone","Is All Day","Is Floating","Column Name","Column Order","View Mode","taskId","parentId","projectKind"
"","Noter","Note","NOTE","","### Stack
He said ""hi"", then left.","N","","","","","0","0","2026-07-01T11:41:52+0000","","-1099511627776","Europe/Copenhagen",,"false",,,"list","1","","NOTE"
"","Talent","Parent task","TEXT","","","N","","","","","5","0","2026-04-29T12:18:50+0000","","1","",,"false","General small fixes","3","list","8","","TASK"
"","Talent","Child task","TEXT","","body","N","","","","","3","0","2026-05-03T17:56:32+0000","","2","",,"false","General small fixes","3","list","7","8","TASK"
"","Talent","Second column","TEXT","","","N","","","","","1","0","2026-03-16T15:19:40+0000","","1","",,"false","semicolon inference","2","list","9","","TASK"
"","Todo","Done thing","TEXT","","","N","","","","","0","2","2026-04-26T12:40:06+0000","2026-07-01T11:32:41+0000","17","",,"false","Server","1","list","25","","TASK"
"","Todo","Given up","TEXT","","","N","","","","","0","-1","2026-04-26T12:40:06+0000","","18","",,"false","Server","1","list","26","","TASK"
"","Inbox","All day task","TEXT","home, errands","","N","2026-07-22T22:00:00+0000","2026-07-22T22:00:00+0000","","","1","0","2026-07-22T23:11:14+0000","","-28587302322176","Europe/Copenhagen","true","false",,,"list","113","","TASK"
"","Inbox","Weekly thing","TEXT","","","N","","2026-07-24T09:30:00+0000","","RRULE:FREQ=WEEKLY;INTERVAL=1;BYDAY=MO","0","0","2026-07-20T19:36:03+0000","","-27487790694400","Europe/Copenhagen","false","false",,,"list","115","","TASK"
''';
    ImportResult conv([String text = tt]) => ticktickToBundle(
      text,
      userId: 'alice',
      zone: cph,
      zoneByName: named,
      now: 1754100000000,
    );
    int utc(String s) => DateTime.parse(s).millisecondsSinceEpoch;

    test('csv rows', () {
      expect(parseCsvRows('a,"b ""q"", c"\r\n"x\ny",z\n'), [
        ['a', 'b "q", c'],
        ['x\ny', 'z'],
      ]);
      expect(parseCsvRows('﻿a,,\n'), [
        ['a', '', ''],
      ]);
    });
    test('rows, projects, sections, order, subtasks, priorities', () {
      final r = conv();
      expect([r.counts['tasks'], r.counts['notes']], [8, 1]);
      expect([
        for (final p in ents(r, 'project')) f(p)['name'],
      ], unorderedEquals(['Noter', 'Talent', 'Todo']));
      final t = byTitle(r);
      expect(f(t['All day task']!)['project_id'], isNull);
      final secs = {
        for (final s in ents(r, 'section'))
          f(s)['name']: f(s)['sort_order'] as int,
      };
      expect(
        secs['semicolon inference']!,
        lessThan(secs['General small fixes']!),
      );
      expect(
        f(t['Parent task']!)['sort_order'] as int,
        lessThan(f(t['Child task']!)['sort_order'] as int),
      );
      expect(f(t['Child task']!)['parent_id'], t['Parent task']!['id']);
      expect(
        [
          for (final n in [
            'Parent task',
            'Child task',
            'Second column',
            'Done thing',
          ])
            f(t[n]!)['priority'],
        ],
        [1, 2, 3, 4],
      );
    });
    test('status, dates, notes, labels, repeats', () {
      final r = conv();
      final t = byTitle(r);
      expect(f(t['Done thing']!)['completed_at'], utc('2026-07-01T11:32:41Z'));
      expect(f(t['Given up']!)['archived_at'], isA<int>());
      expect([r.counts['completed'], r.counts['abandoned']], [1, 1]);
      expect(
        f(t['All day task']!)['due_at'],
        endOfDay(utc('2026-07-22T22:00:00Z'), cph),
      );
      expect(f(t['Weekly thing']!)['due_at'], utc('2026-07-24T09:30:00Z'));
      expect(f(t['Note']!)['notes'], '### Stack\nHe said "hi", then left.');
      expect([for (final l in ents(r, 'label')) f(l)['name']]..sort(), [
        'errands',
        'home',
      ]);
      expect(f(t['Weekly thing']!)['recurrence'], 'FREQ=WEEKLY;BYDAY=MO');
      expect(
        f(
          byTitle(
            conv(
              tt.replaceFirst(
                'RRULE:FREQ=WEEKLY;INTERVAL=1;BYDAY=MO',
                'RRULE:FREQ=MONTHLY',
              ),
            ),
          )['Weekly thing']!,
        )['recurrence'],
        'FREQ=MONTHLY;BYMONTHDAY=24',
      );
      final hourly = conv(
        tt.replaceFirst(
          'RRULE:FREQ=WEEKLY;INTERVAL=1;BYDAY=MO',
          'RRULE:FREQ=HOURLY',
        ),
      );
      expect(f(byTitle(hourly)['Weekly thing']!)['recurrence'], isNull);
      expect(hourly.warnings.map((w) => w.code), contains('repeat'));
    });
    test('bad input', () {
      expect(
        () => ticktickToBundle('a,b\n1,2\n', userId: 'alice'),
        throwsA(isA<ImportFailure>()),
      );
      final mars = conv(
        tt.replaceFirst(
          '"-28587302322176","Europe/Copenhagen","true"',
          '"-28587302322176","Mars/Olympus_Mons","true"',
        ),
      );
      expect(
        mars.warnings.any(
          (w) => w.code == 'timezone' && w.detail == 'Mars/Olympus_Mons',
        ),
        isTrue,
      );
      for (final bad in [
        '2026-02-30T10:00:00+0000',
        '2026-13-01T10:00:00+0000',
        '2026-07-24T24:00:00+0000',
        '2026-07-24T09:60:00+0000',
        '2026-07-24T09:30:00+2500',
      ]) {
        expect(
          f(
            byTitle(
              conv(tt.replaceFirst('"2026-07-24T09:30:00+0000"', '"$bad"')),
            )['Weekly thing']!,
          )['due_at'],
          isNull,
          reason: bad,
        );
      }
    });
    test('imports idempotently with links resolving', () {
      final s = newStore();
      importBundle(s, conv().bundle);
      final n = s.tasks.length;
      importBundle(s, conv().bundle);
      expect([s.tasks.length, s.projects.length], [n, 3]);
      final pids = {for (final p in s.projects) p.id};
      expect(s.sections.every((x) => pids.contains(x.projectId)), isTrue);
    });

    test('extreme inputs: corrupt zip entry, overflow recurrence and non-finite duration never crash', () {
      // Corrupt deflated entry inside a syntactically valid zip archive throws ImportFailure.
      final badEntry = ArchiveFile.stream(
        'Work.csv',
        InputMemoryStream([0xff, 0xff, 0xff, 0xff]),
      );
      final rawZip = ZipEncoder().encode(Archive()..addFile(badEntry));
      // Flip compressed payload bytes so decompression fails when f.content is read.
      final corrupted = [...rawZip];
      for (var i = 30 + 'Work.csv'.length; i < corrupted.length - 22; i++) {
        corrupted[i] ^= 0xaa;
      }
      expect(
        () => readTodoistFiles('bad.zip', corrupted),
        throwsA(isA<ImportFailure>()),
      );

      // Overflow interval in Todoist recurrence returns unsupported recurrence cleanly.
      final r = parseTodoistDate('every 9999999999999999999999 days', now, cph);
      expect(r?.unsupported, 'recurrence');

      // Non-finite DURATION ('Infinity') does not throw on .round().
      const infCsv =
          'TYPE,CONTENT,DESCRIPTION,PRIORITY,INDENT,AUTHOR,RESPONSIBLE,DATE,DATE_LANG,TIMEZONE,DURATION,DURATION_UNIT,DEADLINE,DEADLINE_LANG\n'
          'task,Endless,,4,1,Ann (1),,,,,Infinity,minute,,\n';
      final res = todoist([(name: 'Work.csv', text: infCsv)]);
      expect(f(byTitle(res)['Endless']!)['estimate_min'], isNull);
    });
  });

  testWidgets('Settings imports a Todoist file after showing what it holds', (
    tester,
  ) async {
    final files = PickFile();
    fileIo = files;
    addTearDown(() => fileIo = const FileIo());
    final store = await pumpApp(tester, empty: true);
    Nav.of(tester.element(find.byType(PageHeader).first))
        .go(const Destination(DestKind.settings));
    await settle(tester);
    await tester.tap(find.widgetWithText(ListTile, 'Data'));
    await settle(tester);
    files.next = (name: 'Work.csv', bytes: utf8.encode(csv));
    await tester.ensureVisible(find.byKey(const ValueKey('import-todoist')));
    await tester.tap(find.byKey(const ValueKey('import-todoist')));
    await settle(tester);
    expect(find.byKey(const ValueKey('import-preview')), findsOneWidget);
    expect(
      find.textContaining(
        '9 tasks · 1 project · 2 sections · 2 labels · 2 comments',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Assignees were left out.'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Import'));
    await settle(tester);
    expect(store.projects.map((p) => p.name), ['Work']);
    expect(store.tasks, hasLength(9));

    files.next = (name: 'x.csv', bytes: utf8.encode('a,b\n'));
    await tester.tap(find.byKey(const ValueKey('import-ticktick')));
    await settle(tester);
    expect(find.text('That file is not a TickTick export.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 15));
  });
}
