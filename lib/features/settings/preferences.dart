import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/l10n.dart';
import '../../data/providers.dart';

const _languageKey = 'ui.language';
const _clockKey = 'ui.clock';
const _dwellKey = 'ui.categoryDwell';

/// Sprache, Uhrzeitformat und Verhalten der Kategorieliste.
class AppPreferences {
  const AppPreferences({
    this.language = 'de',
    this.use24h = true,
    this.loadCategoryOnDwell = true,
  });

  final String language;
  final bool use24h;

  /// Am Fernseher: Bleibt der Fokus fünf Sekunden auf einer Kategorie, wird
  /// sie geladen, als hätte man OK gedrückt.
  final bool loadCategoryOnDwell;

  AppPreferences copyWith({
    String? language,
    bool? use24h,
    bool? loadCategoryOnDwell,
  }) => AppPreferences(
    language: language ?? this.language,
    use24h: use24h ?? this.use24h,
    loadCategoryOnDwell: loadCategoryOnDwell ?? this.loadCategoryOnDwell,
  );
}

final appPreferencesProvider =
    AsyncNotifierProvider<AppPreferencesController, AppPreferences>(
      AppPreferencesController.new,
    );

class AppPreferencesController extends AsyncNotifier<AppPreferences> {
  @override
  Future<AppPreferences> build() async {
    final values = await ref.watch(settingsRepositoryProvider).readAll();
    return _apply(
      AppPreferences(
        language: values[_languageKey] == 'en' ? 'en' : 'de',
        use24h: values[_clockKey] != '12',
        loadCategoryOnDwell: values[_dwellKey] != 'off',
      ),
    );
  }

  AppPreferences _apply(AppPreferences preferences) {
    appLanguage = preferences.language;
    appUse24h = preferences.use24h;
    return preferences;
  }

  Future<void> setLanguage(String language) async {
    final current = state.value ?? const AppPreferences();
    await ref.read(settingsRepositoryProvider).write(_languageKey, language);
    state = AsyncData(_apply(current.copyWith(language: language)));
  }

  Future<void> setUse24h(bool use24h) async {
    final current = state.value ?? const AppPreferences();
    await ref
        .read(settingsRepositoryProvider)
        .write(_clockKey, use24h ? '24' : '12');
    state = AsyncData(_apply(current.copyWith(use24h: use24h)));
  }

  Future<void> setLoadCategoryOnDwell(bool value) async {
    final current = state.value ?? const AppPreferences();
    await ref
        .read(settingsRepositoryProvider)
        .write(_dwellKey, value ? null : 'off');
    state = AsyncData(_apply(current.copyWith(loadCategoryOnDwell: value)));
  }
}
