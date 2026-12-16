import 'en.dart';

/// Gewählte Sprache: 'de' oder 'en'. Wird von den Einstellungen gesetzt.
String appLanguage = 'de';

/// Uhrzeit mit 24 Stunden, sonst mit AM und PM.
bool appUse24h = true;

/// Übersetzt einen deutschen Text in die gewählte Sprache. Der deutsche Text
/// ist zugleich der Schlüssel, fehlt eine Übersetzung, erscheint er selbst.
/// Platzhalter wie {0} werden durch [args] ersetzt.
String tr(String german, [List<Object?> args = const []]) {
  var text = appLanguage == 'en' ? english[german] ?? german : german;
  for (var i = 0; i < args.length; i++) {
    text = text.replaceAll('{$i}', '${args[i]}');
  }
  return text;
}
