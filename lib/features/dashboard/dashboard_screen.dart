import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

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
import '../search/search_screen.dart';
import '../settings/settings_screen.dart';
import '../update/update_dialog.dart';
import '../vod/vod_screen.dart';
import 'dashboard_tile.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key, required this.profile});

  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    return AppPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(profile),
          const SizedBox(height: 16),
          if (session.hasError)
            _Notice(
              text: 'Die Zugangsdaten sind auf diesem Gerät nicht lesbar.',
              action: 'Neu eingeben',
              onPressed: () => openLogin(context, profile: profile),
            )
          else if (!profile.isUsable)
            _Notice(
              text: profile.isExpired
                  ? 'Dein Zugang ist am ${profile.expiryText} abgelaufen.'
                  : 'Dein Anbieter meldet für diesen Zugang: '
                        '${profile.statusText}.',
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
  }
}

class _Header extends StatelessWidget {
  const _Header(this.profile);

  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 900;
    return Row(
      children: [
        const AppLogo(size: 48),
        const SizedBox(width: 12),
        const Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: AppWordmark(size: 22),
          ),
        ),
        if (wide) ...[const Clock(), const SizedBox(width: 16)],
        Consumer(
          builder: (context, ref, _) => AppIconButton(
            icon: Icons.refresh_rounded,
            label: 'Katalog aktualisieren',
            bordered: true,
            onPressed: () => unawaited(
              ref.read(catalogSyncControllerProvider.notifier).refresh(),
            ),
          ),
        ),
        const SizedBox(width: 6),
        AppIconButton(
          icon: Icons.play_circle_outline_rounded,
          label: 'Weitersehen',
          bordered: true,
          onPressed: () => openContinueWatching(context),
        ),
        const SizedBox(width: 6),
        AppIconButton(
          icon: Icons.settings_rounded,
          label: 'Einstellungen',
          bordered: true,
          onPressed: () => openSettings(context),
        ),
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
    semanticLabel: 'Profil wechseln, ${profile.name}, ${profile.statusText}',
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
                  Text(
                    profile.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                  Text(
                    'Gültig bis ${profile.expiryText}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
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
        (counts[kind] ?? 0) == 0 ? sync.errors[kind] ?? text : text;

    final live = DashboardTile(
      title: 'Live-TV',
      subtitle: subtitle(MediaKind.live, 'Live-Sender & Catch-up'),
      icon: Icons.live_tv_rounded,
      colors: const [AppColors.cyan, Color(0xFF3B82F6)],
      large: true,
      autofocus: true,
      loading: sync.pending.contains(MediaKind.live),
      onTap: () => openLive(context),
    );
    final movies = DashboardTile(
      title: 'Filme',
      subtitle: subtitle(MediaKind.movie, 'Filme auf Abruf'),
      icon: Icons.movie_rounded,
      colors: const [AppColors.pink, AppColors.violet],
      large: true,
      loading: sync.pending.contains(MediaKind.movie),
      onTap: () => openVod(context, MediaKind.movie),
    );
    final series = DashboardTile(
      title: 'Serien',
      subtitle: subtitle(MediaKind.series, 'Staffeln & Folgen'),
      icon: Icons.video_library_rounded,
      colors: const [Color(0xFF34D399), Color(0xFF0D9488)],
      large: true,
      loading: sync.pending.contains(MediaKind.series),
      onTap: () => openVod(context, MediaKind.series),
    );
    void switchProfile() =>
        unawaited(ref.read(profileRepositoryProvider).signOut());

    final guide = DashboardTile(
      title: 'TV-Guide',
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
      title: 'Suche',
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
              for (final tile in [live, movies, series]) ...[
                SizedBox(height: 124, child: tile),
                const SizedBox(height: _gap),
              ],
              SizedBox(height: 72, child: _ProfileTile(profile, onTap: switchProfile)),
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
        final tileWidth = (constraints.maxWidth - 2 * _gap - 20) / 3;
        final large = (tileWidth * 0.5).clamp(120.0, constraints.maxHeight * 0.5);
        final small = (constraints.maxHeight * 0.13).clamp(60.0, 78.0);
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
                          Expanded(child: live),
                          Expanded(child: movies),
                          Expanded(child: series),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: small,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        spacing: _gap,
                        children: [
                          Expanded(flex: 2, child: _ProfileTile(profile, onTap: switchProfile)),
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
