import 'core/l10n/l10n.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'core/constants/app_info.dart';
import 'core/platform/device.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/app_button.dart';
import 'core/widgets/app_logo.dart';
import 'core/widgets/app_page.dart';
import 'core/widgets/app_shortcuts.dart';
import 'core/widgets/highlight.dart';
import 'data/database/app_database.dart';
import 'data/providers.dart';
import 'features/auth/login_screen.dart';
import 'features/auth/profiles_screen.dart';
import 'features/dashboard/dashboard_screen.dart';
import 'features/settings/preferences.dart';

class DennsIptvApp extends StatefulWidget {
  const DennsIptvApp({super.key});

  @override
  State<DennsIptvApp> createState() => _DennsIptvAppState();
}

class _DennsIptvAppState extends State<DennsIptvApp>
    with WidgetsBindingObserver {
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Wechselt das System die Sprache, folgt die App, wenn sie automatisch ist.
  @override
  void didChangeLocales(List<Locale>? locales) => ProviderScope.containerOf(
    context,
    listen: false,
  ).read(appPreferencesProvider.notifier).systemLanguageChanged();

  /// Texte kommen ohne Kontext aus [tr]. Nach einem Wechsel der Sprache oder
  /// des Zeitformats wird deshalb alles neu gebaut, Stand und Navigation
  /// bleiben erhalten.
  void _rebuildAll() {
    void visit(Element element) {
      element
        ..markNeedsBuild()
        ..visitChildren(visit);
    }

    (context as Element).visitChildren(visit);
  }

  @override
  Widget build(BuildContext context) => Consumer(
    builder: (context, ref, _) {
      ref.listen(appPreferencesProvider, (previous, next) {
        final before = previous?.value ?? const AppPreferences();
        final after = next.value;
        if (after == null ||
            (before.language == after.language &&
                before.use24h == after.use24h)) {
          return;
        }
        WidgetsBinding.instance.addPostFrameCallback((_) => _rebuildAll());
      });
      final language =
          ref.watch(appPreferencesProvider).value?.language ?? 'de';
      return _app(language);
    },
  );

  Widget _app(String language) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: AppInfo.name,
      debugShowCheckedModeBanner: false,
      locale: Locale(language),
      supportedLocales: [Locale('de'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: AppTheme.dark,
      shortcuts: appShortcuts,
      actions: {
        ...WidgetsApp.defaultActions,
        BackIntent: BackAction(_navigatorKey),
      },
      // Auf dem Fernseher wirkt die Schrift aus Sofa-Entfernung größer als
      // gedacht, deshalb etwas kleiner.
      builder: (context, child) => Consumer(
        builder: (context, ref, _) {
          final isTv = ref.watch(isTvProvider);
          // Ohne Zeiger und Markierung laufen lange Texte von selbst.
          final touch =
              !isTv &&
              (!ref.watch(isDesktopProvider) || ref.watch(kioskProvider));
          return MarqueeAlways(
            always: touch,
            child: isTv
                ? MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: const TextScaler.linear(0.82)),
                    child: child!,
                  )
                : child!,
          );
        },
      ),
      home: const _Root(),
    );
  }
}

/// Zeigt je nach Anmeldung Dashboard, Profilauswahl oder Login.
class _Root extends ConsumerWidget {
  const _Root();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(activeProfileProvider);
    final profiles = ref.watch(profilesProvider);

    // Abmelden oder Löschen in den Einstellungen führt zurück zur Auswahl.
    ref.listen(activeProfileProvider, (previous, next) {
      if (previous?.value != null && next.hasValue && next.value == null) {
        Navigator.popUntil(context, (route) => route.isFirst);
      }
    });

    if (active.hasError || profiles.hasError) {
      return _StartError(onRetry: () => ref.invalidate(databaseProvider));
    }
    return switch ((active, profiles)) {
      (AsyncData(value: final Profile profile), _) => DashboardScreen(
        key: ValueKey(profile.id),
        profile: profile,
      ),
      (AsyncData(), AsyncData(value: [])) => const LoginScreen(),
      (AsyncData(), AsyncData(:final value)) => ProfilesScreen(profiles: value),
      _ => AppPage(child: Center(child: AppLogo(size: 200))),
    };
  }
}

class _StartError extends StatelessWidget {
  const _StartError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => AppPage(
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(tr('Die gespeicherten Daten konnten nicht geöffnet werden.')),
          SizedBox(height: 16),
          AppButton(
            label: tr('Erneut versuchen'),
            autofocus: true,
            onPressed: onRetry,
          ),
        ],
      ),
    ),
  );
}
