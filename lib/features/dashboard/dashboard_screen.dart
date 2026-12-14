import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_info.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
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
              child: const UpdateCheck(child: _Tiles()),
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
    final wide = MediaQuery.sizeOf(context).width >= 600;
    return Row(
      children: [
        const AppLogo(),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            AppInfo.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
        if (wide) ...[const Clock(), const SizedBox(width: 20)],
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: wide ? 260 : 160),
          child: FocusCard(
            semanticLabel: 'Konto ${profile.name}, ${profile.statusText}',
            borderRadius: const BorderRadius.all(Radius.circular(28)),
            onTap: () => openSettings(context),
            child: ExcludeSemantics(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 6, 16, 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ProfileAvatar(profile.name, size: 32),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        profile.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(Icons.circle, size: 10, color: profile.statusColor),
                  ],
                ),
              ),
            ),
          ),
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

class _Tiles extends ConsumerWidget {
  const _Tiles();

  static const _gap = 14.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final counts = ref.watch(catalogCountsProvider).value ?? const {};
    final sync = ref.watch(catalogSyncControllerProvider);

    String subtitle(MediaKind kind, String unit) {
      final count = counts[kind] ?? 0;
      if (count > 0) {
        return '${NumberFormat.decimalPattern('de').format(count)} $unit';
      }
      if (sync.pending.contains(kind)) return 'Wird geladen …';
      return sync.errors[kind] ?? 'Keine Einträge';
    }

    final live = DashboardTile(
      title: 'Live-TV',
      subtitle: subtitle(MediaKind.live, 'Sender'),
      icon: Icons.live_tv_rounded,
      colors: const [Color(0xFF2F6BFF), Color(0xFF1497B8)],
      large: true,
      autofocus: true,
      loading: sync.pending.contains(MediaKind.live),
      onTap: () => openLive(context),
    );
    final movies = DashboardTile(
      title: 'Filme',
      subtitle: subtitle(MediaKind.movie, 'Filme'),
      icon: Icons.movie_rounded,
      colors: const [Color(0xFF7A3FF2), Color(0xFFC2409C)],
      large: true,
      loading: sync.pending.contains(MediaKind.movie),
      onTap: () => openVod(context, MediaKind.movie),
    );
    final series = DashboardTile(
      title: 'Serien',
      subtitle: subtitle(MediaKind.series, 'Serien'),
      icon: Icons.video_library_rounded,
      colors: const [Color(0xFFD0403A), Color(0xFFC4650F)],
      large: true,
      loading: sync.pending.contains(MediaKind.series),
      onTap: () => openVod(context, MediaKind.series),
    );
    final small = [
      DashboardTile(
        title: 'TV-Guide',
        icon: Icons.calendar_view_day_rounded,
        onTap: () => openGuide(context),
      ),
      DashboardTile(
        title: 'Weitersehen',
        icon: Icons.play_circle_outline_rounded,
        onTap: () => openContinueWatching(context),
      ),
      DashboardTile(
        title: 'Suche',
        icon: Icons.search_rounded,
        onTap: () => openSearch(context),
      ),
      DashboardTile(
        title: 'Einstellungen',
        icon: Icons.settings_rounded,
        onTap: () => openSettings(context),
      ),
    ];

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
              for (final tile in small) ...[
                SizedBox(height: 64, child: tile),
                const SizedBox(height: _gap),
              ],
            ],
          );
        }
        // Nutzt die volle Höhe, auf flachen Bildschirmen wird gescrollt.
        final height = math.max(constraints.maxHeight, 270.0);
        return SingleChildScrollView(
          child: Container(
            height: height,
            padding: padding,
            child: Column(
              children: [
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: _gap,
                    children: [
                      Expanded(flex: 4, child: live),
                      Expanded(flex: 3, child: movies),
                      Expanded(flex: 3, child: series),
                    ],
                  ),
                ),
                const SizedBox(height: _gap),
                SizedBox(
                  height: math.min(height * 0.24, 110),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: _gap,
                    children: [for (final tile in small) Expanded(child: tile)],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
