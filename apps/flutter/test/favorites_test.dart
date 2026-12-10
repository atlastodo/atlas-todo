// P-7, F-5: favourites are the user's own, in the synced `favorites` map; an older flag counts.

import 'package:atlas/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/app.dart';

void main() {
  testWidgets(
    'P-7, F-5: an older flag counts until the user changes it, which writes the map only',
    (tester) async {
      final store = await pumpApp(tester, empty: true);
      store.applySynced({
        'version': 1,
        'projects': [
          Project(
            id: 'p1',
            name: 'Old',
            color: '#000',
            oldFavorite: true,
          ).toJson(),
          Project(id: 'p2', name: 'Plain', color: '#000').toJson(),
        ],
        'filters': [
          SavedFilter(
            id: 'f1',
            name: 'Old',
            query: 'p1',
            color: '#000',
            oldFavorite: true,
          ).toJson(),
        ],
      });
      final old = store.project('p1')!, plain = store.project('p2')!;
      final filter = store.filters.single;
      expect(store.isFavoriteProject(old), isTrue);
      expect(store.isFavoriteProject(plain), isFalse);
      expect(store.isFavoriteFilter(filter), isTrue);
      expect(store.favoriteProjects.map((p) => p.name), ['Old']);

      store.toggleFavoriteProject(old);
      store.toggleFavoriteProject(plain);
      store.toggleFavoriteFilter(filter);
      expect(store.prefs.favorites, {
        'project:p1': false,
        'project:p2': true,
        'filter:f1': false,
      });
      expect(store.favoriteProjects.map((p) => p.name), ['Plain']);
      // The projects themselves are as they came.
      expect(store.project('p1')!.toJson()['is_favorite'], isTrue);
      expect(store.project('p2')!.toJson()['is_favorite'], isFalse);
      await tester.pump(const Duration(seconds: 15));
    },
  );
}
