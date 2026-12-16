import 'package:denns_iptv/core/widgets/app_button.dart';
import 'package:denns_iptv/data/database/app_database.dart';
import 'package:denns_iptv/features/downloads/download_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'app_harness.dart';

Finder _iconButton(bool Function(String label) test) =>
    find.byWidgetPredicate((w) => w is AppIconButton && test(w.label));

void main() {
  testWidgets('Folgen einzeln und als Staffel herunterladen', (tester) async {
    final app = await AppHarness.create(tester, size: const Size(1280, 720));
    app.server.responses.addAll({
      'get_series': [
        {'series_id': 7, 'name': 'Die Serie', 'category_id': '9'},
      ],
      'get_series_info': {
        'episodes': {
          '1': [
            for (var i = 1; i <= 3; i++)
              {
                'id': '${100 + i}',
                'episode_num': i,
                'title': 'Teil $i',
                'container_extension': 'mkv',
              },
          ],
        },
      },
    });
    await app.addProfile('Anna');
    await app.start();
    await app.waitFor(find.text('SERIEN'));
    await tester.tap(find.text('SERIEN'));
    await app.waitFor(find.text('Die Serie'));
    await tester.tap(find.text('Die Serie'));
    await app.waitFor(find.text('Staffel 1 herunterladen'));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).first),
    );
    final manager = container.read(downloadManagerProvider)!;

    // Eine Folge mitten in der Staffel, nicht nur die erste.
    await tester.tap(_iconButton((l) => l.contains('Teil 2')));
    await tester.pump();
    expect(manager.entries.value.map((e) => e.itemId), [102]);
    expect(manager.entries.value.single.kind, MediaKind.episode);

    // Die Staffel ergänzt die übrigen, ohne Doppelte.
    await tester.tap(find.text('Staffel 1 herunterladen'));
    await app.waitFor(find.textContaining('Folgen in der Warteschlange'));
    expect(manager.entries.value.map((e) => e.itemId).toList()..sort(), [
      101,
      102,
      103,
    ]);
  });
}
