import '../database/app_database.dart';

/// Einfache Schlüssel-Wert-Ablage für Einstellungen des Geräts.
class SettingsRepository {
  SettingsRepository(this._db);

  final AppDatabase _db;

  Future<Map<String, String>> readAll() async => {
    for (final setting in await _db.select(_db.appSettings).get())
      setting.key: setting.value,
  };

  /// `null` entfernt den Eintrag, es gilt dann wieder der Standard.
  Future<void> write(String key, String? value) async {
    if (value == null) {
      await (_db.delete(
        _db.appSettings,
      )..where((row) => row.key.equals(key))).go();
    } else {
      await _db
          .into(_db.appSettings)
          .insertOnConflictUpdate(AppSetting(key: key, value: value));
    }
  }
}
