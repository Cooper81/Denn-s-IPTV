import 'package:denns_iptv/data/repositories/favorites_match.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Der Vergleich übergeht Länderkennung und Bildqualität', () {
    expect(favoriteNameKey('DE: Das Erste HD'), 'daserste');
    expect(favoriteNameKey('[DE] Das Erste FHD'), 'daserste');
    expect(favoriteNameKey('|DE| Das Erste'), 'daserste');
    expect(favoriteNameKey('DE - Das Erste 4K'), 'daserste');
    expect(favoriteNameKey('Ted - Der Film'), 'tedderfilm');
    expect(favoriteNameKey('Первый канал HD'), 'первыйканал');
  });

  test('Zuordnung bei einem anderen Anbieter', () {
    final matcher = NameMatcher({
      10: 'DE: Das Erste HD',
      11: 'DE: Das Erste FHD',
      12: 'ZDF',
      13: 'Sport 1',
    });
    // Gleiche Nummer, gleicher Name.
    expect(matcher.resolve(12, 'ZDF'), 12);
    // Andere Nummer: der Name entscheidet.
    expect(matcher.resolve(99, 'ZDF'), 12);
    // Die Nummer gehört hier einem anderen Sender.
    expect(matcher.resolve(13, 'ZDF'), 12);
    // Unter mehreren Fassungen die mit derselben Qualität.
    expect(matcher.resolve(1, '[DE] Das Erste FHD'), 11);
    expect(matcher.resolve(1, 'Das Erste'), 10);
    // Unbekannt, ohne Namen und ohne Katalog.
    expect(matcher.resolve(12, 'Arte'), isNull);
    expect(matcher.resolve(77, null), 77);
    expect(NameMatcher(const {}).resolve(5, 'ZDF'), 5);
  });
}
