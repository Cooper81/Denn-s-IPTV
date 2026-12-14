import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';

import 'tables.dart';

export 'tables.dart' show MediaKind;

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    Profiles,
    Categories,
    CategorySettings,
    Channels,
    Movies,
    SeriesItems,
    DetailCache,
    EpgPrograms,
    SyncStates,
    Favorites,
    WatchProgress,
    AppSettings,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  /// SQLite läuft dabei in einem eigenen Isolate und blockiert nie die
  /// Oberfläche.
  factory AppDatabase.open() => AppDatabase(
    driftDatabase(
      name: 'denns_iptv',
      native: DriftNativeOptions(
        databaseDirectory: getApplicationSupportDirectory,
        setup: (db) {
          // Deutlich weniger Schreibzugriffe auf langsamem Flash-Speicher.
          db.execute('PRAGMA journal_mode = WAL');
          db.execute('PRAGMA synchronous = NORMAL');
        },
      ),
    ),
  );

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (migrator, from, _) async {
      if (from < 2) await migrator.createTable(appSettings);
    },
    beforeOpen: (_) => customStatement('PRAGMA foreign_keys = ON'),
  );
}
