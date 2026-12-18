/// Ordnet Favoriten über den Namen zu. Die Nummern eines Anbieters gelten nicht
/// bei einem anderen Anbieter oder Konto, die Namen meist schon.
library;

/// Länderkennung vorneweg: „DE: “, „[DE] “, „|DE| “ oder „DE - “. Nur in
/// Großbuchstaben, sonst verlöre zum Beispiel „Ted - Der Film“ seinen Anfang.
final _prefix = RegExp(
  r'^\s*(\[[A-Z]{2,4}\]|\|[A-Z]{2,4}\||[A-Z]{2,3}\s*[:|]|[A-Z]{2,3}\s+-\s)\s*',
);

/// Angaben zur Bildqualität, die von Anbieter zu Anbieter wechseln.
final _quality = RegExp(
  r'\b(uhd|fhd|hd|sd|4k|8k|hevc|h\.?265|1080p?|720p?|50fps|raw)\b',
);

final _noise = RegExp(r'[^\p{L}\p{N}]', unicode: true);

String _withoutPrefix(String name) =>
    name.replaceFirst(_prefix, '').trim().toLowerCase();

/// Vergleichsschlüssel: „DE: Das Erste HD“ ergibt „daserste“.
String favoriteNameKey(String name) =>
    _withoutPrefix(name)
        .replaceAll(_quality, ' ')
        .replaceAll('ä', 'ae')
        .replaceAll('ö', 'oe')
        .replaceAll('ü', 'ue')
        .replaceAll('ß', 'ss')
        .replaceAll(_noise, '');

/// Findet die Einträge einer Sicherung im Katalog eines Bereichs.
class NameMatcher {
  /// [catalog] enthält Kennung und Name aller Einträge des Bereichs.
  NameMatcher(this.catalog) {
    for (final MapEntry(:key, :value) in catalog.entries) {
      (_exact[value] ??= []).add(key);
      final nameKey = favoriteNameKey(value);
      if (nameKey.isNotEmpty) (_similar[nameKey] ??= []).add(key);
    }
  }

  final Map<int, String> catalog;
  final _exact = <String, List<int>>{};
  final _similar = <String, List<int>>{};

  /// Die Kennung in diesem Katalog, `null`, wenn es den Namen nicht gibt. Ohne
  /// Namen (alte Sicherung) oder ohne Katalog bleibt [id].
  int? resolve(int id, String? name) {
    if (name == null || catalog.isEmpty || catalog[id] == name) return id;
    final exact = _exact[name];
    if (exact != null) return exact.first;
    final candidates = _similar[favoriteNameKey(name)];
    if (candidates == null) return null;
    if (candidates.contains(id)) return id;
    // Unter mehreren Fassungen die mit derselben Bildqualität.
    final wanted = _withoutPrefix(name);
    return candidates.firstWhere(
      (candidate) => _withoutPrefix(catalog[candidate]!) == wanted,
      orElse: () => candidates.first,
    );
  }
}
