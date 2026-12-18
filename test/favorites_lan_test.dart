import 'dart:io';

import 'package:denns_iptv/features/favorites/favorites_lan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final here = [InternetAddress.loopbackIPv4];
  const wait = Duration(milliseconds: 300);

  test('Ein anderes Gerät findet die Freigabe und holt sie', () async {
    final source = FavoritesLan(port: 47901);
    final other = FavoritesLan(port: 47901);
    addTearDown(source.stop);
    expect(await other.fetch(targets: here, wait: wait), isNull);

    await source.share('{"app":"denns-iptv","name":"Öffentlich"}');
    expect(
      await other.fetch(targets: here, wait: wait),
      '{"app":"denns-iptv","name":"Öffentlich"}',
    );
    // Neu kopiert ersetzt die frühere Freigabe.
    await source.share('neu');
    expect(await other.fetch(targets: here, wait: wait), 'neu');

    await source.stop();
    expect(await other.fetch(targets: here, wait: wait), isNull);
  });

  test('Die Freigabe endet von selbst', () async {
    final source = FavoritesLan(
      port: 47902,
      duration: const Duration(milliseconds: 100),
    );
    addTearDown(source.stop);
    await source.share('kurz');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(
      await FavoritesLan(port: 47902).fetch(targets: here, wait: wait),
      isNull,
    );
  });
}
