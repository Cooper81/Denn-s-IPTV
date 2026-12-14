import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'remote_input.dart';
import 'remote_server.dart';

/// Adresse und PIN der laufenden Fernbedienung.
class RemoteState {
  const RemoteState({required this.url, required this.pin});

  final String url;
  final String pin;
}

/// Ermittelt die Adresse im Heimnetz. Austauschbar für Tests.
final localAddressProvider = Provider<Future<String?> Function()>(
  (ref) => () async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    final addresses = [
      for (final interface in interfaces)
        for (final address in interface.addresses)
          if (!address.isLoopback && !address.isLinkLocal) address.address,
    ];
    bool isHome(String a) =>
        a.startsWith('192.168.') ||
        a.startsWith('10.') ||
        RegExp(r'^172\.(1[6-9]|2\d|3[01])\.').hasMatch(a);
    return addresses.where(isHome).firstOrNull ?? addresses.firstOrNull;
  },
);

final remoteProvider = NotifierProvider<RemoteController, RemoteState?>(
  RemoteController.new,
);

class RemoteController extends Notifier<RemoteState?> {
  RemoteServer? _server;

  @override
  RemoteState? build() {
    ref.onDispose(() => unawaited(_server?.stop()));
    return null;
  }

  /// `false`, wenn kein Netzwerk gefunden wurde.
  Future<bool> start() async {
    if (_server != null) return true;
    final address = await ref.read(localAddressProvider)();
    if (address == null) return false;
    final server = RemoteServer(onKey: pressRemoteKey, onText: setRemoteText);
    try {
      await server.start(port: 8765);
    } on SocketException {
      // Der feste Port ist belegt, dann nimmt das System einen freien.
      await server.start();
    }
    _server = server;
    state = RemoteState(url: 'http://$address:${server.port}', pin: server.pin);
    return true;
  }

  Future<void> stop() async {
    final server = _server;
    _server = null;
    state = null;
    await server?.stop();
  }
}
