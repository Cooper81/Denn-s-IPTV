import '../../core/l10n/l10n.dart';

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform/device.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_logo.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/clock.dart';
import '../../core/widgets/focus_card.dart';
import '../../data/catalog_sync_controller.dart';
import '../../data/database/app_database.dart';
import '../../data/providers.dart';
import '../../data/repositories/profile_repository.dart';
import '../auth/account_status.dart';
import '../auth/profiles_screen.dart';
import '../continue_watching/continue_screen.dart';
import '../downloads/downloads_screen.dart';
import '../epg/guide_screen.dart';
import '../live/live_screen.dart';
import '../nas/nas_library.dart';
import '../nas/watch_sync.dart';
import '../search/search_screen.dart';
import '../settings/about_screen.dart' show appVersionProvider;
import '../settings/settings_screen.dart';
import '../update/update_dialog.dart';
import '../vod/vod_screen.dart';
import 'dashboard_tile.dart';
import '../../core/widgets/marquee_text.dart';

const _liveColors = [AppColors.cyan, Color(0xFF3B82F6)];
const _movieColors = [AppColors.pink, AppColors.violet];
const _seriesColors = [Color(0xFF34D399), Color(0xFF0D9488)];
const _closeColors = [Color(0xFFFB7185), Color(0xFFE11D48)];

/// Ob die Startseite einen Knopf zum Beenden zeigt. Austauschbar für Tests.
final showCloseButtonProvider = Provider<bool>((ref) => Platform.isLinux);

Future<void> _confirmQuit(BuildContext context, WidgetRef ref) async {
  final quit = ref.read(quitAppProvider);
  final sure = await confirm(
    context,
    title: tr('App beenden?'),
    message: tr('Laufende Downloads und Aufnahmen enden dabei.'),
    action: tr('Beenden'),
  );
  if (sure) quit();
}

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key, required this.profile});

  final Profile profile;

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  static const _twice = Duration(seconds: 2);

  DateTime? _backAt;

  Profile get profile => widget.profile;

  @override
  void initState() {
    super.initState();
    // Beim Start holt die App, was auf anderen Geräten gesehen wurde.
    unawaited(ref.read(watchSyncProvider).run());
  }

  /// Erst das zweite Zurück kurz nacheinander beendet die App ganz.
  void _onBack() {
    final now = DateTime.now();
    final last = _backAt;
    if (last != null && now.difference(last) < _twice) {
      ref.read(quitAppProvider)();
      return;
    }
    _backAt = now;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: _twice,
          content: Text(tr('Noch einmal Zurück, um die App zu beenden')),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final page = AppPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(profile),
          const SizedBox(height: 16),
          if (session.hasError)
            _Notice(
              text: tr('Die Zugangsdaten sind auf diesem Gerät nicht lesbar.'),
              action: tr('Neu eingeben'),
              onPressed: () => openLogin(context, profile: profile),
            )
          else if (!profile.isUsable)
            _Notice(
              text: profile.isExpired
                  ? tr('Dein Zugang ist am {0} abgelaufen.', [
                      profile.expiryText,
                    ])
                  : tr('Dein Anbieter meldet für diesen Zugang: {0}.', [
                      profile.statusText,
                    ]),
            ),
          Expanded(
            child: CallbackShortcuts(
              bindings: {
                const SingleActivator(
                  LogicalKeyboardKey.keyF,
                  control: true,
                ): () =>
                    openSearch(context),
              },
              child: UpdateCheck(child: _Tiles(profile)),
            ),
          ),
        ],
      ),
    );
    // Am Computer schließt man das Fenster, Esc soll dort nichts beenden.
    if (ref.watch(isDesktopProvider)) return page;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: page,
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header(this.profile);

  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 900;
    return Row(
      children: [
        // Groß genug, dass man den Namen im Logo lesen kann.
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppLogo(
                  // Auf kleinen Bildschirmen brauchen die Kacheln den Platz.
                  size: width >= 600 && MediaQuery.sizeOf(context).height >= 500
                      ? 96
                      : 64,
                ),
                // Welche Version installiert ist, sieht man gleich hier.
                if (ref.watch(appVersionProvider).value case final version?)
                  // Immer einzeilig: Umbrochen würde die Kopfzeile höher,
                  // etwa am schmalen Linux-Bildschirm mit Beenden-Knopf.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      tr('Version {0}', [version]),
                      maxLines: 1,
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (wide) ...[const Clock(), const SizedBox(width: 16)],
        Consumer(
          builder: (context, ref, _) => AppIconButton(
            icon: Icons.refresh_rounded,
            label: tr('Katalog aktualisieren'),
            bordered: true,
            accent: _liveColors,
            onPressed: () => unawaited(
              ref.read(catalogSyncControllerProvider.notifier).refresh(),
            ),
          ),
        ),
        const SizedBox(width: 6),
        AppIconButton(
          icon: Icons.play_circle_outline_rounded,
          label: tr('Weitersehen'),
          bordered: true,
          accent: _movieColors,
          onPressed: () => openContinueWatching(context),
        ),
        const SizedBox(width: 6),
        AppIconButton(
          icon: Icons.settings_rounded,
          label: tr('Einstellungen'),
          bordered: true,
          accent: _seriesColors,
          onPressed: () => openSettings(context),
        ),
        // Auf Linux oft ein Touchdisplay ohne Fensterleiste: Ohne diesen Knopf
        // ließe sich die App nicht schließen.
        if (ref.watch(showCloseButtonProvider)) ...[
          const SizedBox(width: 6),
          AppIconButton(
            icon: Icons.power_settings_new_rounded,
            label: tr('App beenden'),
            bordered: true,
            accent: _closeColors,
            onPressed: () => unawaited(_confirmQuit(context, ref)),
          ),
        ],
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text, this.action, this.onPressed});

  final String text;
  final String? action;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.error.withValues(alpha: 0.14),
        borderRadius: AppTheme.radius,
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            const Icon(Icons.warning_amber_rounded, color: AppColors.error),
            const SizedBox(width: 12),
            Expanded(child: Text(text)),
            if (action case final action?)
              AppButton(label: action, onPressed: onPressed),
          ],
        ),
      ),
    ),
  );
}

/// Das aktive Konto unten links: Name, Laufzeit und Zustand.
class _ProfileTile extends StatelessWidget {
  const _ProfileTile(this.profile, {required this.onTap});

  final Profile profile;

  /// Öffnet die Profilauswahl.
  final VoidCallback onTap;

  static const _edge = LinearGradient(
    colors: [Color(0x9922D3EE), Color(0x998B5CF6)],
  );

  Widget _chip(Widget child, Color color) => DecoratedBox(
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: color.withValues(alpha: 0.35)),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      child: child,
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) =>
        _card(context, wide: constraints.maxWidth >= 400),
  );

  Widget _card(BuildContext context, {required bool wide}) => FocusCard(
    semanticLabel: tr('Profil wechseln, {0}, {1}', [
      profile.name,
      profile.statusText,
    ]),
    onTap: onTap,
    focusedScale: 1.03,
    borderRadius: const BorderRadius.all(Radius.circular(22)),
    fillOnFocus: false,
    color: AppColors.surface.withValues(alpha: 0.55),
    outline: _edge,
    child: ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          children: [
            ProfileAvatar(profile.name, size: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MarqueeText(
                    profile.name,
                    maxLines: 1,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                  MarqueeText(
                    tr('Gültig bis {0}', [profile.expiryText]),
                    maxLines: 1,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            if (wide) ...[
              const SizedBox(width: 8),
              _chip(
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 5,
                  children: [
                    const Icon(
                      Icons.devices_rounded,
                      size: 14,
                      color: AppColors.textMuted,
                    ),
                    Text(
                      '${profile.activeConnections}/${profile.maxConnections}',
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
                AppColors.textMuted,
              ),
              const SizedBox(width: 6),
              _chip(
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 5,
                  children: [
                    Icon(
                      Icons.check_circle_rounded,
                      size: 14,
                      color: profile.statusColor,
                    ),
                    Text(
                      profile.statusText,
                      style: TextStyle(
                        color: profile.statusColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                profile.statusColor,
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _Tiles extends ConsumerWidget {
  const _Tiles(this.profile);

  final Profile profile;

  static const _gap = 14.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final counts = ref.watch(catalogCountsProvider).value ?? const {};
    final sync = ref.watch(catalogSyncControllerProvider);

    /// Der feste Text, bei einem Ladefehler ohne Daten die Fehlermeldung.
    String subtitle(MediaKind kind, String text) =>
        (counts[kind] ?? 0) == 0 ? tr(sync.errors[kind] ?? text) : text;

    String? amount(MediaKind kind, String name) {
      final count = counts[kind] ?? 0;
      return count == 0
          ? null
          : '${NumberFormat.decimalPattern(appLanguage).format(count)} $name';
    }

    final live = DashboardTile(
      title: 'Live-TV',
      subtitle: subtitle(MediaKind.live, tr('Live-Sender & Catch-up')),
      detail: amount(MediaKind.live, tr('Sender')),
      icon: Icons.live_tv_rounded,
      colors: _liveColors,
      large: true,
      autofocus: true,
      loading: sync.pending.contains(MediaKind.live),
      onTap: () => openLive(context),
    );
    final movies = DashboardTile(
      title: tr('Filme'),
      subtitle: subtitle(MediaKind.movie, tr('Filme auf Abruf')),
      detail: amount(MediaKind.movie, tr('Filme')),
      icon: Icons.movie_rounded,
      colors: _movieColors,
      large: true,
      loading: sync.pending.contains(MediaKind.movie),
      onTap: () => openVod(context, MediaKind.movie),
    );
    final series = DashboardTile(
      title: tr('Serien'),
      subtitle: subtitle(MediaKind.series, tr('Staffeln & Folgen')),
      detail: amount(MediaKind.series, tr('Serien')),
      icon: Icons.video_library_rounded,
      colors: _seriesColors,
      large: true,
      loading: sync.pending.contains(MediaKind.series),
      onTap: () => openVod(context, MediaKind.series),
    );
    // Die vierte Kachel gibt es nur, wenn sie eingeschaltet ist und das NAS
    // antwortet.
    final shown = ref.watch(nasLibraryProvider).value?.visible ?? false;
    final shares = ref.watch(nasLibraryFoldersProvider);
    final nas = !shown || shares.isEmpty || !ref.watch(nasReachableProvider)
        ? null
        : DashboardTile(
            title: tr('Meine Videos'),
            subtitle: tr('Vom eigenen NAS'),
            detail: shares.length == 1
                ? shares.single.$1.name
                : tr('{0} Ordner', [shares.length]),
            icon: Icons.video_collection_rounded,
            colors: const [Color(0xFFFB923C), Color(0xFFEA580C)],
            large: true,
            onTap: () => unawaited(openNasLibrary(context)),
          );
    final main = [live, movies, series, ?nas];

    void switchProfile() =>
        unawaited(ref.read(profileRepositoryProvider).signOut());

    final guide = DashboardTile(
      title: tr('TV-Guide'),
      icon: Icons.calendar_view_day_rounded,
      colors: const [Color(0xFFFBBF24), Color(0xFFF59E0B)],
      onTap: () => openGuide(context),
    );
    final downloads = DashboardTile(
      title: 'Downloads',
      icon: Icons.download_rounded,
      colors: const [Color(0xFF818CF8), Color(0xFF6366F1)],
      onTap: () => openDownloads(context),
    );
    final search = DashboardTile(
      title: tr('Suche'),
      icon: Icons.search_rounded,
      colors: const [Color(0xFF60A5FA), Color(0xFF3B82F6)],
      onTap: () => openSearch(context),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        // Rand für Fokusrahmen und Vergrößerung.
        const padding = EdgeInsets.all(10);
        if (constraints.maxWidth < 600) {
          return ListView(
            padding: padding,
            children: [
              for (final tile in main) ...[
                SizedBox(height: 124, child: tile),
                const SizedBox(height: _gap),
              ],
              SizedBox(
                height: 72,
                child: _ProfileTile(profile, onTap: switchProfile),
              ),
              const SizedBox(height: _gap),
              for (final tile in [guide, downloads, search]) ...[
                SizedBox(height: 64, child: tile),
                const SizedBox(height: _gap),
              ],
            ],
          );
        }
        // Die Kacheln bleiben handlich und stehen in der Mitte, auch auf
        // hohen Bildschirmen. Auf flachen wird gescrollt.
        final tileWidth =
            (constraints.maxWidth - (main.length - 1) * _gap - 20) /
            main.length;
        // Die großen Kacheln füllen gut die halbe Höhe, werden aber nicht
        // höher als breit.
        final double limit = constraints.maxHeight * 0.56;
        final large = (tileWidth * 0.95)
            .clamp(math.min(130.0, limit), limit)
            .toDouble();
        final small = (constraints.maxHeight * 0.17).clamp(64.0, 108.0);
        // Mit vier großen Kacheln steht die untere Reihe in denselben Spalten.
        final aligned = main.length == 4;
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Padding(
              padding: padding,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: _gap,
                  children: [
                    SizedBox(
                      height: large,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: _gap,
                        children: [
                          for (final tile in main) Expanded(child: tile),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: small,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: _gap,
                        children: [
                          Expanded(
                            flex: aligned ? 1 : 2,
                            child: _ProfileTile(profile, onTap: switchProfile),
                          ),
                          Expanded(child: guide),
                          Expanded(child: downloads),
                          Expanded(child: search),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
