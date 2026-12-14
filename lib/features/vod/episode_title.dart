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
  return name.isEmpty ? 'Folge $number' : name;
}

/// "S2 F5"
String episodeCode(int season, int episode) => 'S$season F$episode';
