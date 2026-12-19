import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/nas/device_folder.dart';
import '../../data/nas/nas_client.dart';
import '../../data/nas/nas_proxy.dart';
import '../../data/nas/nas_server.dart';
import '../../data/nas/smb_nas_client.dart';
import '../../data/providers.dart';

final nasRepositoryProvider = Provider(
  (ref) => NasRepository(
    ref.watch(settingsRepositoryProvider),
    ref.watch(passwordStoreProvider),
  ),
);

/// Öffnet die Verbindung zu einem NAS. Austauschbar für Tests.
final nasClientFactoryProvider =
    Provider<Future<NasClient> Function(NasServer server, String password)>(
      (ref) =>
          (server, password) => SmbNasClient.open(
            host: server.host,
            username: server.username,
            password: password,
          ),
    );

final nasServersProvider =
    AsyncNotifierProvider<NasServersController, List<NasServer>>(
      NasServersController.new,
    );

class NasServersController extends AsyncNotifier<List<NasServer>> {
  @override
  Future<List<NasServer>> build() => ref.watch(nasRepositoryProvider).read();

  Future<NasServer> save(NasServer server, {String password = ''}) async {
    final saved = await ref
        .read(nasRepositoryProvider)
        .save(server, password: password);
    state = AsyncData(await ref.read(nasRepositoryProvider).read());
    return saved;
  }

  Future<void> delete(NasServer server) async {
    await ref.read(nasRepositoryProvider).delete(server);
    ref.read(nasConnectionsProvider).forget(server.id);
    state = AsyncData(await ref.read(nasRepositoryProvider).read());
  }
}

/// Offene Verbindungen, je Server eine. Sie halten, bis das NAS ausgewählt
/// wird oder die App endet.
class NasConnections {
  NasConnections(this._ref);

  final Ref _ref;
  final _clients = <int, Future<NasClient>>{};

  Future<NasClient> clientFor(int serverId) =>
      _clients.putIfAbsent(serverId, () async {
        // Ein angetippter Ordner auf dem Gerät.
        if (isDeviceFolder(serverId)) {
          final folders = DeviceFolders(_ref.read(settingsRepositoryProvider));
          return DeviceFolderClient((await folders.treeOf(serverId))!);
        }
        final servers = await _ref.read(nasServersProvider.future);
        final server = servers.firstWhere((s) => s.id == serverId);
        final password = await _ref
            .read(nasRepositoryProvider)
            .passwordOf(server);
        return _ref.read(nasClientFactoryProvider)(server, password);
      });

  /// Verwirft eine Verbindung, zum Beispiel nach einem Fehler.
  void forget(int serverId) {
    final client = _clients.remove(serverId);
    if (client != null) {
      unawaited(client.then((c) => c.close()).catchError((_) {}));
    }
  }

  void closeAll() {
    for (final id in _clients.keys.toList()) {
      forget(id);
    }
  }
}

final nasConnectionsProvider = Provider((ref) {
  final connections = NasConnections(ref);
  ref.onDispose(connections.closeAll);
  return connections;
});

final nasProxyProvider = Provider((ref) {
  final proxy = NasProxy(ref.read(nasConnectionsProvider).clientFor);
  ref.onDispose(() => unawaited(proxy.close()));
  return proxy;
});
