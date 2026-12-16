// L10N-4: names sorted and searched in the app language's alphabet.

import 'package:atlas/core/collate.dart';
import 'package:flutter_test/flutter_test.dart';

List<String> sorted(List<String> names, String lang) =>
    [...names]..sort((a, b) => compareText(a, b, lang));

void main() {
  test(
    'L10N-4: English folds accents and ligatures onto their base letters',
    () {
      expect(
        sorted([
          'Zebra',
          'Éclair',
          'apple',
          'Æble',
          'eel',
          'Ørsted',
          'Ost',
        ], 'en'),
        ['Æble', 'apple', 'Éclair', 'eel', 'Ørsted', 'Ost', 'Zebra'],
      );
      expect(searchFold('Café Straße', 'en'), 'cafe strasse');
    },
  );

  test(
    'L10N-4: Danish keeps æ, ø, å as letters after z, ä and ö with them',
    () {
      expect(
        sorted(['Åbent', 'Ærø', 'Zebra', 'Øl', 'aften', 'Äble', 'ost'], 'da'),
        ['aften', 'ost', 'Zebra', 'Äble', 'Ærø', 'Øl', 'Åbent'],
      );
      expect(searchFold('Øl', 'da'), 'øl');
      expect(searchFold('Øl', 'da').contains('o'), isFalse);
      expect(searchFold('Café', 'da'), 'cafe');
    },
  );

  test('L10N-4: Spanish ñ follows n; Polish ł follows l', () {
    expect(sorted(['ñu', 'nube', 'oso'], 'es'), ['nube', 'ñu', 'oso']);
    expect(sorted(['łódź', 'lato', 'mama'], 'pl'), ['lato', 'łódź', 'mama']);
  });

  test('L10N-4: case does not order; a tie puts the plain letter first', () {
    expect(sorted(['banana', 'Apple', 'cherry'], 'en'), [
      'Apple',
      'banana',
      'cherry',
    ]);
    expect(sorted(['résumé', 'resume'], 'en'), ['resume', 'résumé']);
  });
}
