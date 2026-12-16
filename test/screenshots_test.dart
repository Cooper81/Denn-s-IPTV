// Erzeugt die Bilder für die Homepage aus erfundenen Beispieldaten.
// Aufruf: SCREENSHOTS=1 flutter test test/screenshots_test.dart
import 'dart:io';

import 'package:denns_iptv/core/widgets/app_button.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';

Finder _icon(String label) =>
    find.byWidgetPredicate((w) => w is AppIconButton && w.label == label);

Future<void> _font(String family, List<String> files) async {
  final loader = FontLoader(family);
  for (final file in files) {
    final bytes = File(file).readAsBytesSync();
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
  }
  await loader.load();
}

Future<void> _shot(WidgetTester tester, String name) async {
  autoUpdateGoldenFiles = true;
  await expectLater(
    find.byType(MaterialApp).first,
    matchesGoldenFile('shots/$name.png'),
  );
}

void main() {
  final enabled = Platform.environment['SCREENSHOTS'] == '1';

  testWidgets('Bilder für die Homepage', skip: !enabled, (tester) async {
    await _font('Roboto', ['C:/Windows/Fonts/segoeui.ttf']);
    final home = Platform.environment['USERPROFILE']!.replaceAll(r'\', '/');
    final icons =
        '$home/develop/flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf';
    await _font('MaterialIcons', [icons]);
    await _font('packages/material_ui/MaterialIcons', [icons]);
    final app = await AppHarness.create(
      tester,
      size: const Size(1280, 720),
      isDesktop: true,
    );
    const movies = [
      'Der letzte Leuchtturm',
      'Nachtzug nach Lissabon',
      'Sturm über dem Fjord',
      'Die Spur der Wüste',
      'Rotes Licht',
      'Ein Sommer in Triest',
      'Hinter dem Spiegel',
      'Das Echo der Berge',
    ];
    app.server.responses.addAll({
      'get_live_categories': [
        {'category_id': '1', 'category_name': 'Nachrichten'},
        {'category_id': '2', 'category_name': 'Sport'},
        {'category_id': '3', 'category_name': 'Dokumentationen'},
      ],
      'get_live_streams': [
        for (final (i, name) in [
          'Tagesblick',
          'Welt Aktuell',
          'Sportarena 1',
          'Sportarena 2',
          'Natur & Tiere',
          'Geschichte HD',
          'Kinowelt',
          'Musik Express',
        ].indexed)
          {
            'stream_id': i + 1,
            'name': name,
            'category_id': '${i % 3 + 1}',
            'epg_channel_id': 'epg$i',
            'tv_archive': 1,
            'tv_archive_duration': 3,
          },
      ],
      'get_vod_categories': [
        {'category_id': '1', 'category_name': 'Spannung'},
        {'category_id': '2', 'category_name': 'Drama'},
      ],
      'get_vod_streams': [
        for (final (i, name) in movies.indexed)
          {
            'stream_id': i + 1,
            'name': name,
            'category_id': '${i % 2 + 1}',
            'container_extension': 'mkv',
            'rating': '${6 + i % 4}',
            'added': '${1700000000 + i}',
          },
      ],
      'get_series_categories': [
        {'category_id': '9', 'category_name': 'Krimi'},
      ],
      'get_series': [
        {'series_id': 7, 'name': 'Die Küstenwache', 'category_id': '9'},
        {'series_id': 8, 'name': 'Zwischen den Zeilen', 'category_id': '9'},
      ],
      'get_series_info': {
        'info': {'plot': 'Ein Team ermittelt an der Nordseeküste.'},
        'episodes': {
          '1': [
            for (var i = 1; i <= 6; i++)
              {
                'id': '${100 + i}',
                'episode_num': i,
                'season': 1,
                'title': 'Die Küstenwache - S01E0$i - Folge $i',
                'container_extension': 'mkv',
                'info': {'duration_secs': '2700'},
              },
          ],
        },
      },
    });
    final programs = [
      AppHarness.program('Vorhin', -100, -20),
      AppHarness.program('Das Nachtjournal', -20, 40),
      AppHarness.program('Wetter und Sport', 40, 100),
    ];
    app.server.responses['get_simple_data_table'] = {'epg_listings': programs};
    app.server.responses['get_short_epg'] = {
      'epg_listings': programs.skip(1).toList(),
    };
    await app.addProfile('Anna');
    await app.start();
    await app.waitForCatalog();
    await _shot(tester, 'startseite');

    await tester.tap(find.text('LIVE-TV'));
    await app.waitFor(find.text('Tagesblick'));
    await tester.tap(find.text('Tagesblick').first);
    await app.waitFor(find.text('Jetzt aufnehmen'));
    await _shot(tester, 'live-tv');
    await app.press(LogicalKeyboardKey.escape);

    await tester.tap(find.text('FILME'));
    await app.waitFor(find.text('Der letzte Leuchtturm'));
    await _shot(tester, 'filme');
    await app.press(LogicalKeyboardKey.escape);

    await tester.tap(find.text('SERIEN'));
    await app.waitFor(find.text('Die Küstenwache'));
    await tester.tap(find.text('Die Küstenwache'));
    await app.waitFor(find.textContaining('Folge 1'));
    await _shot(tester, 'serie');
    await app.press(LogicalKeyboardKey.escape);
    await app.press(LogicalKeyboardKey.escape);

    await tester.tap(_icon('Einstellungen'));
    await app.waitFor(find.text('KONTO'));
    await _shot(tester, 'einstellungen');
    await app.press(LogicalKeyboardKey.escape);
    await tester.tap(find.text('Downloads'));
    await app.waitFor(find.text('Lokal'));
    await _shot(tester, 'downloads');
  });
}
