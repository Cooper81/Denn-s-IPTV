import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/l10n.dart';
import '../../data/providers.dart';

const _languageKey = 'ui.language';
const _clockKey = 'ui.clock';
const _dwellKey = 'ui.categoryDwell';
const _dwellSecondsKey = 'ui.categoryDwellSeconds';
const _dwellEntersKey = 'ui.categoryDwellEnters';

/// Die Sprache des Systems, soweit die App sie kennt: Deutsch, sonst Englisch.
String systemLanguage() =>
    WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'de'
    ? 'de'
    : 'en';

/// Wartezeiten zur Auswahl, in Sekunden.
const dwellSecondsOptions = [2, 3, 4, 5, 7, 10, 15];

/// Sprache, Uhrzeitformat und Verhalten der Kategorieliste.
class AppPreferences {
  const AppPreferences({
    this.language = 'de',
    this.automaticLanguage = false,
    this.use24h = true,
    this.loadCategoryOnDwell = true,
    this.dwellSeconds = 5,
    this.dwellEntersList = false,
  });

  /// Die Sprache, in der die App gerade ist: 'de' oder 'en'.
  final String language;

  /// Ob [language] der des Systems folgt, statt selbst gewählt zu sein.
  final bool automaticLanguage;
  final bool use24h;

  /// Am Fernseher: Bleibt der Fokus fünf Sekunden auf einer Kategorie, wird
  /// sie geladen, als hätte man OK gedrückt.
  final bool loadCategoryOnDwell;

  /// Wie lange der Fokus auf einer Kategorie liegen muss.
  final int dwellSeconds;

  /// Ob der Fokus nach dem Laden in die Senderliste springt. Sonst bleibt er
  /// links bei den Kategorien.
  final bool dwellEntersList;

  AppPreferences copyWith({
    String? language,
    bool? automaticLanguage,
    bool? use24h,
    bool? loadCategoryOnDwell,
    int? dwellSeconds,
    bool? dwellEntersList,
  }) => AppPreferences(
    language: language ?? this.language,
    automaticLanguage: automaticLanguage ?? this.automaticLanguage,
    use24h: use24h ?? this.use24h,
    loadCategoryOnDwell: loadCategoryOnDwell ?? this.loadCategoryOnDwell,
    dwellSeconds: dwellSeconds ?? this.dwellSeconds,
    dwellEntersList: dwellEntersList ?? this.dwellEntersList,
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
    // Ohne eigene Wahl folgt die App der Sprache des Systems.
    final chosen = values[_languageKey];
    final automatic = chosen != 'de' && chosen != 'en';
    return _apply(
      AppPreferences(
        language: automatic ? systemLanguage() : chosen!,
        automaticLanguage: automatic,
        use24h: values[_clockKey] != '12',
        loadCategoryOnDwell: values[_dwellKey] != 'off',
        dwellSeconds: switch (int.tryParse(values[_dwellSecondsKey] ?? '')) {
          final seconds? when seconds >= 1 && seconds <= 60 => seconds,
          _ => 5,
        },
        dwellEntersList: values[_dwellEntersKey] == 'on',
      ),
    );
  }

  AppPreferences _apply(AppPreferences preferences) {
    appLanguage = preferences.language;
    appUse24h = preferences.use24h;
    return preferences;
  }

  /// [language] ist 'de', 'en' oder 'auto' für die Sprache des Systems.
  Future<void> setLanguage(String language) async {
    final current = state.value ?? const AppPreferences();
    final automatic = language != 'de' && language != 'en';
    await ref
        .read(settingsRepositoryProvider)
        .write(_languageKey, automatic ? 'auto' : language);
    state = AsyncData(
      _apply(
        current.copyWith(
          language: automatic ? systemLanguage() : language,
          automaticLanguage: automatic,
        ),
      ),
    );
  }

  /// Das System hat seine Sprache gewechselt: die App folgt, wenn sie darf.
  void systemLanguageChanged() {
    final current = state.value;
    if (current == null || !current.automaticLanguage) return;
    final language = systemLanguage();
    if (language == current.language) return;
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

  Future<void> setDwellSeconds(int seconds) async {
    final current = state.value ?? const AppPreferences();
    await ref
        .read(settingsRepositoryProvider)
        .write(_dwellSecondsKey, seconds == 5 ? null : '$seconds');
    state = AsyncData(_apply(current.copyWith(dwellSeconds: seconds)));
  }

  Future<void> setDwellEntersList(bool value) async {
    final current = state.value ?? const AppPreferences();
    await ref
        .read(settingsRepositoryProvider)
        .write(_dwellEntersKey, value ? 'on' : null);
    state = AsyncData(_apply(current.copyWith(dwellEntersList: value)));
  }
}
