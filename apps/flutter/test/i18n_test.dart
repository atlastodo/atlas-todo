// L10N-1: the app's language.

import 'dart:convert';
import 'dart:io';

import 'package:atlas/core/format.dart';
import 'package:atlas/core/strings.dart';
import 'package:atlas/ui/nav.dart';
import 'package:atlas/ui/widgets/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

Future<String> readAsset(String path) async => File(path).readAsString();

void main() {
  tearDown(() => Strings.use('en', const {}));

  test('every catalog loads; the original’s strings and this port’s both translate', () async {
    for (final lang in appLanguages.keys) {
      await Strings.load(lang, readAsset);
      expect(Strings.language, lang);
      if (lang == 'en') {
        expect(tr('Today'), 'Today');
        continue;
      }
      expect(tr('Today'), isNot('Today'), reason: lang);
      expect(
        tr('Keyboard shortcuts'),
        isNot('Keyboard shortcuts'),
        reason: lang,
      );
    }
    await Strings.load('da', readAsset);
    expect(tr('Today'), 'I dag');
    expect(tr('Undo'), 'Fortryd');
    expect(tr('Some words nobody translated'), 'Some words nobody translated');
  });

  test(
    'an unknown language falls back to English; placeholders fill in',
    () async {
      await Strings.load('xx', readAsset);
      expect(Strings.language, 'en');
      Strings.use('t', {'{{n}} tasks': '{{n}} opgaver'});
      expect(tr('{{n}} tasks', {'n': 3}), '3 opgaver');
    },
  );

  test(
    'the supplement catalogs translate the same strings in every language',
    () {
      // Polish alone adds plural forms (`<other text>#few`/`#many`, L10N-2).
      Set<Object?> plain(Map m) => {
        for (final k in m.keys)
          if (!'$k'.endsWith('#few') && !'$k'.endsWith('#many')) k,
      };
      final keys = plain(
        jsonDecode(File('assets/locales/extra/da.json').readAsStringSync())
            as Map,
      );
      for (final lang in appLanguages.keys.where((l) => l != 'en')) {
        final m = jsonDecode(
          File('assets/locales/extra/$lang.json').readAsStringSync(),
        ) as Map;
        expect(plain(m), keys, reason: lang);
        expect(
          m.values.every((v) => v is String && v.isNotEmpty),
          isTrue,
          reason: lang,
        );
      }
    },
  );

  testWidgets(
    'switching the language redraws the app in it and sets quick add’s too',
    (tester) async {
      final store = await pumpApp(tester);
      expect(find.text('Today'), findsWidgets);
      Nav.of(tester.element(find.byType(PageHeader).first))
          .go(const Destination(DestKind.settings));
      await settle(tester);
      await tester.tap(find.widgetWithText(ListTile, 'Appearance'));
      await settle(tester);
      expect(find.byKey(const ValueKey('language')), findsOneWidget);
      await tester.runAsync(() => store.setLanguage('de', readAsset));
      await settle(tester);
      expect(store.prefs.language, 'de');
      expect(find.text('Heute'), findsWidgets);
      expect(find.text('Einstellungen'), findsWidgets);
      await tester.runAsync(() => store.setLanguage('en', readAsset));
      await settle(tester);
      expect(find.text('Today'), findsWidgets);
      await tester.pump(const Duration(seconds: 15));
    },
  );

  test('a count takes the language’s plural form (L10N-2)', () {
    Strings.use('pl', {
      '{{count}} task': '{{count}} zadanie',
      '{{count}} tasks': '{{count}} zadań',
      '{{count}} tasks#few': '{{count}} zadania',
      '{{count}} tasks#many': '{{count}} zadań',
    });
    String n(int k) => trn('{{count}} task', '{{count}} tasks', k);
    expect(n(1), '1 zadanie');
    expect(n(3), '3 zadania');
    expect(n(22), '22 zadania');
    expect(n(5), '5 zadań');
    expect(n(12), '12 zadań');
    Strings.use('fr', {
      '{{count}} task': '{{count}} tâche',
      '{{count}} tasks': '{{count}} tâches',
    });
    expect(n(0), '0 tâche');
    expect(n(2), '2 tâches');
    Strings.use('en', const {});
    expect(n(0), '0 tasks');
    expect(n(1), '1 task');
  });

  test('every string the app shows has a translation in every language, with its placeholders (L10N-3)', () async {
    // Every literal passed to tr() or trn() in lib/.
    const lit = r'''(?:'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)")''';
    String text(RegExpMatch m, int i) => (m.group(i) ?? m.group(i + 1)!)
        .replaceAllMapped(RegExp(r'\\(.)'), (e) => e[1]!);
    final keys = <String>{}, plurals = <String>{};
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final src = f.readAsStringSync();
      for (final m in RegExp('\\btr\\(\\s*$lit').allMatches(src)) {
        keys.add(text(m, 1));
      }
      for (final m in RegExp(
        '\\btrn\\(\\s*$lit\\s*,\\s*$lit',
      ).allMatches(src)) {
        keys.add(text(m, 1));
        keys.add(text(m, 3));
        plurals.add(text(m, 3));
      }
    }
    expect(keys.length, greaterThan(500));
    Set<String> holes(String s) => {
      for (final m in RegExp(r'\{\{(\w+)\}\}').allMatches(s)) m[1]!,
    };
    for (final lang in appLanguages.keys.where((l) => l != 'en')) {
      await Strings.load(lang, readAsset);
      final missing = [
        for (final k in keys)
          if (!Strings.has(k)) k,
        if (lang == 'pl')
          for (final p in plurals)
            for (final form in ['few', 'many'])
              if (!Strings.has('$p#$form')) '$p#$form',
      ];
      expect(missing, isEmpty, reason: '$lang has no translation for these');
      for (final k in keys) {
        expect(
          holes(Strings.lookup(k)),
          holes(k),
          reason: '$lang: “$k” → “${Strings.lookup(k)}”',
        );
      }
    }
  });

  test(
    'month and weekday names keep the language’s case and form (L10N-2)',
    () {
      final wed = DateTime(2026, 12, 9, 12).millisecondsSinceEpoch;
      Strings.use('da', const {});
      expect(weekdaysLongSun0[3], 'onsdag');
      expect(monthsLong[11], 'december');
      expect(monthsHeading[11], 'December');
      expect(formatDayHeadingShort(wed), 'Ons 9 dec');
      Strings.use('pl', const {});
      expect(monthsLong[11], 'grudnia');
      expect(monthsHeading[11], 'Grudzień');
      Strings.use('de', const {});
      expect(monthsLong[11], 'Dezember');
      Strings.use('en', const {});
      expect(monthsLong[11], 'December');
      expect(formatDayHeadingShort(wed), 'Wed 9 Dec');
    },
  );

  test(
    'L10N-1: the Archive screen and the action Archive have their own words',
    () async {
      expect(trc('Archive', 'place'), 'Archive');
      await Strings.load('de', readAsset);
      expect(trc('Archive', 'place'), 'Archiv');
      expect(tr('Archive'), 'Archivieren');
    },
  );
}
