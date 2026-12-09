// L10N-1: the app's language.

import 'dart:convert';
import 'dart:io';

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
      final keys = (jsonDecode(
        File('assets/locales/extra/da.json').readAsStringSync(),
      ) as Map).keys.toSet();
      for (final lang in appLanguages.keys.where((l) => l != 'en')) {
        final m = jsonDecode(
          File('assets/locales/extra/$lang.json').readAsStringSync(),
        ) as Map;
        expect(m.keys.toSet(), keys, reason: lang);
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
}
