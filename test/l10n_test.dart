import 'dart:io';

import 'package:denns_iptv/core/l10n/en.dart';
import 'package:denns_iptv/core/l10n/l10n.dart';
import 'package:denns_iptv/core/utils/time_text.dart';
import 'package:flutter_test/flutter_test.dart';

/// Alle Texte, die im Code fest in `tr(…)` stehen.
Iterable<String> _keys() sync* {
  final call = RegExp(
    r'''\btr\(\s*((?:'(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*")(?:\s*(?:'(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*"))*)''',
  );
  final part = RegExp(r''''((?:\\.|[^'\\])*)'|"((?:\\.|[^"\\])*)"''');
  for (final file in Directory('lib').listSync(recursive: true)) {
    if (file is! File || !file.path.endsWith('.dart')) continue;
    for (final match in call.allMatches(file.readAsStringSync())) {
      yield part
          .allMatches(match[1]!)
          .map((m) => m[1] ?? m[2]!)
          .join()
          .replaceAll(r'\n', '\n')
          .replaceAll(r"\'", "'");
    }
  }
}

void main() {
  tearDown(() {
    appLanguage = 'de';
    appUse24h = true;
  });

  test('Jeder Text im Code hat eine englische Übersetzung', () {
    final missing = {
      for (final key in _keys())
        if (!english.containsKey(key)) key,
    };
    expect(missing, isEmpty);
  });

  test('Übersetzen mit Platzhaltern, unbekannte Texte bleiben', () {
    expect(tr('Gültig bis {0}', ['1.1.']), 'Gültig bis 1.1.');
    appLanguage = 'en';
    expect(tr('Gültig bis {0}', ['1.1.']), 'Valid until 1.1.');
    expect(tr('Unbekannt'), 'Unbekannt');
    for (final MapEntry(:key, :value) in english.entries) {
      for (final placeholder in RegExp(r'\{\d\}').allMatches(key)) {
        expect(value, contains(placeholder[0]), reason: key);
      }
    }
  });

  test('Uhrzeit mit 24 oder 12 Stunden', () {
    final time = DateTime(2026, 1, 1, 15, 5);
    expect(timeText(time), '15:05');
    appUse24h = false;
    expect(timeText(time), '3:05 PM');
  });
}
