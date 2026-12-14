import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/focus_card.dart';
import '../../data/database/app_database.dart';
import '../catalog/catalog_providers.dart';
import '../epg/channel_program_screen.dart';
import '../epg/program_progress.dart';
import '../player/playback.dart';
import 'channel_logo.dart';
import 'live_providers.dart';

/// Zeile der Senderliste mit der laufenden Sendung.
class ChannelTile extends ConsumerWidget {
  const ChannelTile(
    this.channel, {
    super.key,
    required this.showActions,
    required this.onHighlight,
  });

  static const height = 72.0;

  final Channel channel;

  /// Knöpfe für Favorit und Programm direkt in der Zeile.
  final bool showActions;
  final VoidCallback onHighlight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final program = ref.watch(nowNextProvider(channel)).value?.now;
    final favorite = ref.watch(
      favoriteIdsProvider(MediaKind.live)
          .select((ids) => ids.value?.contains(channel.streamId) ?? false),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: FocusCard(
              focusedScale: 1.02,
              borderRadius: const BorderRadius.all(Radius.circular(12)),
              onHighlight: onHighlight,
              onTap: () {
                onHighlight();
                ref.playLive(context, channel, program: program);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    ChannelLogo(channel),
                    const SizedBox(width: 12),
                    Expanded(child: _Texts(channel, program)),
                    if (favorite && !showActions) ...[
                      const SizedBox(width: 8),
                      const Icon(
                        Icons.star_rounded,
                        size: 18,
                        color: AppColors.warning,
                      ),
                    ],
                    if (channel.archiveDays > 0) ...[
                      const SizedBox(width: 8),
                      const Icon(
                        Icons.history_rounded,
                        size: 18,
                        color: AppColors.textMuted,
                        semanticLabel: 'Catch-up verfügbar',
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (showActions) ...[
            AppIconButton(
              icon: favorite ? Icons.star_rounded : Icons.star_border_rounded,
              label: favorite
                  ? '${channel.name} aus Favoriten entfernen'
                  : '${channel.name} zu Favoriten',
              onPressed: () =>
                  ref.toggleFavorite(MediaKind.live, channel.streamId),
            ),
            AppIconButton(
              icon: Icons.event_note_rounded,
              label: 'Programm von ${channel.name}',
              onPressed: () => openChannelProgram(context, channel),
            ),
          ],
        ],
      ),
    );
  }
}

class _Texts extends ConsumerWidget {
  const _Texts(this.channel, this.program);

  final Channel channel;
  final EpgProgram? program;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(currentMinuteProvider);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          channel.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        if (program case final program?) ...[
          Text(
            program.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
          ),
          const SizedBox(height: 4),
          ProgramProgress(program, now: now),
        ],
      ],
    );
  }
}
