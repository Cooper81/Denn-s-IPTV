import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/l10n/l10n.dart';
import '../../data/providers.dart';

const _languageKey = 'ui.language';
const _clockKey = 'ui.clock';

/// Sprache und Uhrzeitformat der App.
class AppPreferences {
  const AppPreferences({this.language = 'de', this.use24h = true});

  final String language;
  final bool use24h;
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
    state = AsyncData(
      _apply(AppPreferences(language: language, use24h: current.use24h)),
    );
  }

  Future<void> setUse24h(bool use24h) async {
    final current = state.value ?? const AppPreferences();
    await ref
        .read(settingsRepositoryProvider)
        .write(_clockKey, use24h ? '24' : '12');
    state = AsyncData(
      _apply(AppPreferences(language: current.language, use24h: use24h)),
    );
  }
}
