// PA-4: task search, ranked and in the app language's alphabet.

import 'package:atlas/core/strings.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  tearDown(() => Strings.use('en', const {}));

  testWidgets(
    'PA-4: title before notes, word starts and whole words first, open first',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      store.addTask(title: 'Buy bread', notes: '');
      store.addTask(title: 'Garden', notes: 'paint the shed');
      store.addTask(title: 'Repaint door');
      final done = store.addTask(title: 'Paint fence');
      store.toggleTask(done);
      store.addTask(title: 'Paint walls');
      expect(store.search('paint').map((t) => t.title), [
        'Paint walls',
        'Repaint door',
        'Garden',
        'Paint fence',
      ]);
      expect(store.search('  '), isEmpty);
      await tester.pump(const Duration(seconds: 15));
    },
  );

  testWidgets(
    'PA-4, L10N-4: accents fold in English, own letters stay in Danish',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      store.addTask(title: 'Café visit');
      store.addTask(title: 'Køb øl');
      store.addTask(title: 'Kob olie');
      expect(store.search('cafe').map((t) => t.title), ['Café visit']);
      expect(store.search('ol').map((t) => t.title), ['Køb øl', 'Kob olie']);
      Strings.use('da', const {});
      expect(store.search('ol').map((t) => t.title), ['Kob olie']);
      expect(store.search('øl').map((t) => t.title), ['Køb øl']);
      expect(store.search('cafe').map((t) => t.title), ['Café visit']);
      await tester.pump(const Duration(seconds: 15));
    },
  );
}
