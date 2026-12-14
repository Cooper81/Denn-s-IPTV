import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'database/app_database.dart';
import 'providers.dart';
import 'repositories/catalog_sync.dart';
import 'xtream/xtream_exception.dart';

class CatalogSyncStatus {
  const CatalogSyncStatus({
    this.pending = const {},
    this.errors = const {},
    this.revision = 0,
  });

  /// Bereiche, die noch laden oder auf ihren Abruf warten.
  final Set<MediaKind> pending;
  final Map<MediaKind, String> errors;

  /// Steigt mit jedem fertigen Bereich. Wer Katalogdaten anzeigt, beobachtet
  /// diesen Wert und liest danach neu.
  final int revision;

  bool get isRunning => pending.isNotEmpty;
}

/// Hält den Katalog der laufenden Sitzung aktuell: nach der Anmeldung alles
/// Veraltete, auf Wunsch alles.
class CatalogSyncController extends Notifier<CatalogSyncStatus> {
  /// Kennung des laufenden Durchgangs. Ein Profilwechsel macht ihn ungültig.
  Object? _run;

  @override
  CatalogSyncStatus build() {
    final session = ref.watch(sessionProvider.select((value) => value.value));
    _run = null;
    ref.onDispose(() => _run = null);
    if (session != null) {
      // Erst nach build() darf der Zustand verändert werden.
      unawaited(Future.microtask(() => _sync(session, force: false)));
    }
    return const CatalogSyncStatus();
  }

  Future<void> refresh() async {
    final session = ref.read(sessionProvider).value;
    if (session != null && !state.isRunning) await _sync(session, force: true);
  }

  Future<void> _sync(ProfileSession session, {required bool force}) async {
    if (!ref.mounted || ref.read(sessionProvider).value != session) return;
    final run = _run = Object();
    bool cancelled() => !ref.mounted || _run != run;

    unawaited(_refreshAccount(session));
    final sync = ref.read(catalogSyncProvider);
    final pending = <MediaKind>{};
    for (final kind in CatalogSync.kinds) {
      if (force || await sync.isStale(session.profileId, kind)) {
        pending.add(kind);
      }
    }
    if (cancelled()) return;

    final errors = <MediaKind, String>{};
    void publish({bool changed = false}) => state = CatalogSyncStatus(
      pending: {...pending},
      errors: {...errors},
      revision: state.revision + (changed ? 1 : 0),
    );
    publish();
    for (final kind in pending.toList()) {
      String? error;
      try {
        await sync.sync(session.profileId, session.credentials, kind);
      } on XtreamException catch (exception) {
        error = exception.message;
      } catch (_) {
        error = 'Die Daten konnten nicht gespeichert werden.';
      }
      if (cancelled()) return;
      pending.remove(kind);
      if (error != null) errors[kind] = error;
      publish(changed: error == null);
    }
  }

  /// Die Kontodaten sind nur Beiwerk. Schlägt der Abruf fehl, bleiben die
  /// letzten Werte stehen.
  Future<void> _refreshAccount(ProfileSession session) async {
    try {
      final profile = await ref.read(activeProfileProvider.future);
      if (profile?.id != session.profileId || !ref.mounted) return;
      await ref.read(profileRepositoryProvider).refreshAccount(profile!);
    } catch (_) {
      return;
    }
  }
}

final catalogSyncControllerProvider =
    NotifierProvider<CatalogSyncController, CatalogSyncStatus>(
      CatalogSyncController.new,
    );

/// Anzahl der gespeicherten Einträge je Bereich.
final catalogCountsProvider = FutureProvider<Map<MediaKind, int>>((ref) async {
  final session = ref.watch(sessionProvider.select((value) => value.value));
  ref.watch(catalogSyncControllerProvider.select((status) => status.revision));
  if (session == null) return const {};
  return {
    for (final kind in CatalogSync.kinds)
      kind: await session.catalog.count(kind),
  };
});
