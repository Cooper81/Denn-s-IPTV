import 'dart:io';

import 'package:denns_iptv/core/widgets/network_picture.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('zeigt das Bild, bei Fehlern den Ersatz', (tester) async {
    final server = await tester.runAsync(() async {
      HttpOverrides.global = null;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final png = File('assets/branding/icon_256.png').readAsBytesSync();
      server.listen((request) async {
        if (request.uri.path == '/bild.png') {
          request.response.add(png);
        } else {
          request.response.statusCode = 404;
        }
        await request.response.close();
      });
      return server;
    });
    final base = 'http://127.0.0.1:${server!.port}';

    Future<void> show(String? url) async {
      await tester.pumpWidget(
        Center(
          child: NetworkPicture(
            url,
            key: ValueKey(url),
            width: 100,
            height: 150,
            fallback: const Placeholder(),
          ),
        ),
      );
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
    }

    await show('$base/bild.png');
    expect(find.byType(Placeholder), findsNothing);
    final picture = tester.widget<RawImage>(find.byType(RawImage));
    // Klein dekodiert, nicht in voller Auflösung.
    expect(picture.image!.width, lessThanOrEqualTo(256));
    expect(tester.getSize(find.byType(RawImage)), const Size(100, 150));

    await show('$base/fehlt.png');
    expect(find.byType(Placeholder), findsOneWidget);
    await show(null);
    expect(find.byType(Placeholder), findsOneWidget);
    // Offen gehaltene Verbindungen laufen nach 15 Sekunden ab.
    await tester.pump(const Duration(seconds: 20));
    await tester.runAsync(() => server.close(force: true));
  });
}
