import '../../core/l10n/l10n.dart';

/// Name der Folge ohne das, was viele Panels voranstellen, zum Beispiel
/// "Meine Serie - S01E03 - Der Anfang". Ohne eigenen Namen "Folge 3".
String episodeTitle(String title, {required int number}) {
  final match = RegExp(
    r's\d{1,3}\s*[ex]\s*\d{1,4}',
    caseSensitive: false,
  ).firstMatch(title);
  final name = (match == null ? title : title.substring(match.end))
      .replaceFirst(RegExp(r'^[\s\-–—:.|_]+'), '')
      .trim();
  return name.isEmpty ? tr('Folge {0}', [number]) : name;
}

/// "S2 F5"
String episodeCode(int season, int episode) =>
    'S$season ${appLanguage == 'en' ? 'E' : 'F'}$episode';
