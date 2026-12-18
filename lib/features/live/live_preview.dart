import '../../core/l10n/l10n.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/time_text.dart';
import '../../core/widgets/app_button.dart';
import '../../data/database/app_database.dart';
import '../catalog/catalog_providers.dart';
import '../epg/channel_program_screen.dart';
import '../favorites/folder_dialogs.dart';
import '../recordings/record_dialogs.dart';
import '../epg/program_progress.dart';
import '../player/player_engine.dart';
import 'channel_logo.dart';
import 'live_providers.dart';

/// Rechte Spalte: Vorschauvideo, Sender und Programm.
class LiveDetails extends ConsumerWidget {
  const LiveDetails({
    super.key,
    required this.channel,
    required this.engine,
    required this.previewed,
    required this.showActions,
    required this.onFullscreen,
  });

  final Channel channel;

  /// Läuft nur, solange eine Vorschau gestartet wurde.
  final PlayerEngine? engine;
  final Channel? previewed;
  final bool showActions;
  final VoidCallback onFullscreen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final programs = ref.watch(nowNextProvider(channel));
    final now = ref.watch(currentMinuteProvider);
    final current = programs.value?.now;
    final next = programs.value?.next;
    final favorite =
        ref
            .watch(favoriteIdsProvider(MediaKind.live))
            .value
            ?.contains(channel.streamId) ??
        false;
    final isPreviewed = previewed?.streamId == channel.streamId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: _Video(engine: engine, onFullscreen: onFullscreen),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: WhileRecording(
            channel.streamId,
            builder: (context, recording) => AppButton(
              label: recording ? tr('Aufnahme beenden') : tr('Jetzt aufnehmen'),
              icon: recording
                  ? Icons.stop_circle_rounded
                  : Icons.fiber_manual_record_rounded,
              onPressed: () =>
                  toggleRecording(context, ref, channel, current: current),
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 52,
                      height: 38,
                      padding: const EdgeInsets.all(3),
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.all(Radius.circular(7)),
                      ),
                      child: ChannelLogo(channel, width: 46, height: 32),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            channel.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            isPreviewed
                                ? tr('Nochmal tippen für Vollbild')
                                : tr('Tippen für die Vorschau'),
                            style: const TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      favorite
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      color: favorite ? AppColors.pink : AppColors.textMuted,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (current != null)
                  _NowCard(current, now: now)
                else if (next == null && !programs.isLoading)
                  Text(
                    tr('Keine Programmdaten'),
                    style: TextStyle(color: AppColors.textMuted),
                  ),
                if (next != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    tr('Danach · {0}', [timeText(next.start)]),
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    next.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                if (showActions)
                  Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 10,
                      children: [
                        AppButton(
                          label: channel.archiveDays > 0
                              ? tr('Programm & Archiv')
                              : tr('Programm'),
                          icon: Icons.event_note_rounded,
                          onPressed: () => openChannelProgram(context, channel),
                        ),
                        AppButton(
                          label: tr('Zu Ordner'),
                          icon: Icons.folder_special_rounded,
                          onPressed: () => pickFolders(
                            context,
                            MediaKind.live,
                            channel.streamId,
                          ),
                        ),
                        AppButton(
                          label: favorite
                              ? tr('Favorit entfernen')
                              : tr('Zu Favoriten'),
                          icon: favorite
                              ? Icons.favorite_rounded
                              : Icons.favorite_border_rounded,
                          onPressed: () => unawaited(
                            ref.toggleFavorite(
                              MediaKind.live,
                              channel.streamId,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Video extends StatelessWidget {
  const _Video({required this.engine, required this.onFullscreen});

  final PlayerEngine? engine;
  final VoidCallback onFullscreen;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 16 / 9,
    child: ClipRRect(
      borderRadius: const BorderRadius.all(Radius.circular(12)),
      child: ColoredBox(
        color: Colors.black,
        child: engine == null
            ? const Center(
                child: Icon(
                  Icons.play_circle_outline_rounded,
                  size: 44,
                  color: AppColors.textMuted,
                ),
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  engine!.buildVideo(BoxFit.contain),
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: AppIconButton(
                      icon: Icons.fullscreen_rounded,
                      label: tr('Vollbild'),
                      gradient: AppGradients.selected,
                      onPressed: onFullscreen,
                    ),
                  ),
                ],
              ),
      ),
    ),
  );
}

class _NowCard extends StatelessWidget {
  const _NowCard(this.program, {required this.now});

  final EpgProgram program;
  final DateTime now;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: Color(0x80232B5A),
      borderRadius: BorderRadius.all(Radius.circular(12)),
    ),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                timeRangeText(program.start, program.stop),
                style: const TextStyle(
                  color: AppColors.cyan,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
              const SizedBox(width: 8),
              DecoratedBox(
                decoration: const BoxDecoration(
                  color: AppColors.cyan,
                  borderRadius: BorderRadius.all(Radius.circular(4)),
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text(
                    tr('JETZT'),
                    style: TextStyle(
                      color: Color(0xFF05060D),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            program.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          ProgramProgress(program, now: now),
          if (program.description case final text?) ...[
            const SizedBox(height: 8),
            Text(
              text,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
            ),
          ],
        ],
      ),
    ),
  );
}
