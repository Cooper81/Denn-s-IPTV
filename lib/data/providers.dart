import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'database/app_database.dart';
import 'repositories/catalog_repository.dart';
import 'repositories/catalog_sync.dart';
import 'repositories/epg_repository.dart';
import 'repositories/pin_repository.dart';
import 'repositories/profile_repository.dart';
import 'repositories/settings_repository.dart';
import 'repositories/user_data_repository.dart';
import 'xtream/xtream_client.dart';
import 'xtream/xtream_credentials.dart';

final databaseProvider = Provider<AppDatabase>((ref) {
  final database = AppDatabase.open();
  ref.onDispose(database.close);
  return database;
});

final settingsRepositoryProvider = Provider(
  (ref) => SettingsRepository(ref.watch(databaseProvider)),
);

final pinRepositoryProvider = Provider(
  (ref) => PinRepository(ref.watch(databaseProvider)),
);

final passwordStoreProvider = Provider<PasswordStore>(
  (ref) => const SecurePasswordStore(),
);

final profileRepositoryProvider = Provider(
  (ref) => ProfileRepository(
    ref.watch(databaseProvider),
    ref.watch(passwordStoreProvider),
  ),
);

final profilesProvider = StreamProvider(
  (ref) => ref.watch(profileRepositoryProvider).watchAll(),
);

/// `null`, solange niemand angemeldet ist.
final activeProfileProvider = StreamProvider(
  (ref) => ref.watch(profileRepositoryProvider).watchActive(),
);

final catalogSyncProvider = Provider(
  (ref) => CatalogSync(ref.watch(databaseProvider)),
);

/// Alles, was zu einem angemeldeten Profil gehört.
class ProfileSession {
  ProfileSession(AppDatabase db, this.profileId, this.credentials)
    : client = XtreamClient(credentials),
      userData = UserDataRepository(db, profileId) {
    catalog = CatalogRepository(db, client, profileId);
    epg = EpgRepository(db, client, profileId);
  }

  final int profileId;
  final XtreamCredentials credentials;
  final XtreamClient client;
  final UserDataRepository userData;
  late final CatalogRepository catalog;
  late final EpgRepository epg;
}

/// Die Sitzung des aktiven Profils, `null` ohne Anmeldung. Sie wird nur bei
/// anderem Profil oder geänderten Zugangsdaten neu aufgebaut, nicht bei jeder
/// Aktualisierung der Kontodaten.
final sessionProvider = FutureProvider<ProfileSession?>((ref) async {
  final database = ref.watch(databaseProvider);
  final profiles = ref.watch(profileRepositoryProvider);
  await ref.watch(
    activeProfileProvider.selectAsync(
      (profile) => (profile?.id, profile?.credentialsVersion),
    ),
  );
  final profile = await ref.read(activeProfileProvider.future);
  if (profile == null) return null;
  final credentials = await profiles.credentialsOf(profile);
  final session = ProfileSession(database, profile.id, credentials);
  ref.onDispose(session.client.close);
  return session;
});
