import '../../core/l10n/l10n.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/focus_card.dart';
import '../../core/widgets/marquee_text.dart';
import '../../data/database/app_database.dart';
import '../catalog/catalog_providers.dart';
import '../epg/channel_program_screen.dart';
import '../favorites/folder_dialogs.dart';
import 'channel_logo.dart';
import 'live_providers.dart';

/// Zeile der Senderliste mit Nummer, Logo und laufender Sendung.
class ChannelTile extends ConsumerWidget {
  const ChannelTile(
    this.channel, {
    super.key,
    required this.number,
    required this.showActions,
    required this.onHighlight,
    required this.onOpen,
    this.handle,
  });

  static const height = 64.0;

  final Channel channel;
  final int number;

  /// Knöpfe für Favorit und Programm direkt in der Zeile.
  final bool showActions;
  final VoidCallback onHighlight;

  /// Wird mit der laufenden Sendung aufgerufen.
  final void Function(EpgProgram? program) onOpen;

  /// Die Streifen zum Ziehen, solange sich ein Ordner anordnen lässt.
  final Widget? handle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final program = ref.watch(nowNextProvider(channel)).value?.now;
    final favorite = ref.watch(
      favoriteIdsProvider(MediaKind.live)
          .select((ids) => ids.value?.contains(channel.streamId) ?? false),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: FocusCard(
              focusedScale: 1.015,
              borderRadius: const BorderRadius.all(Radius.circular(14)),
              color: Colors.transparent,
              onHighlight: onHighlight,
              onTap: () {
                onHighlight();
                onOpen(program);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: Row(
                  children: [
                    // Beim Anordnen zählt die Nummer nicht, der Platz bleibt frei.
                    if (handle == null)
                      SizedBox(
                        width: 30,
                        child: Text(
                          '$number',
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    Container(
                      width: 48,
                      height: 36,
                      padding: const EdgeInsets.all(3),
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.all(Radius.circular(7)),
                      ),
                      child: ChannelLogo(channel, width: 42, height: 30),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: _Texts(channel, program)),
                    if (channel.archiveDays > 0) ...[
                      const SizedBox(width: 8),
                      Icon(
                        Icons.history_rounded,
                        size: 18,
                        color: AppColors.textMuted,
                        semanticLabel: tr('Catch-up verfügbar'),
                      ),
                    ],
                    if (!showActions) ...[
                      const SizedBox(width: 8),
                      Icon(
                        favorite
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        size: 20,
                        color: favorite ? AppColors.pink : AppColors.textMuted,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (showActions) ...[
            AppIconButton(
              icon: favorite
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              color: favorite ? AppColors.pink : null,
              label: favorite
                  ? tr('{0} aus Favoriten entfernen', [channel.name])
                  : tr('{0} zu Favoriten', [channel.name]),
              onPressed: () =>
                  ref.toggleFavorite(MediaKind.live, channel.streamId),
            ),
            AppIconButton(
              icon: Icons.folder_special_rounded,
              label: tr('{0} zu Ordner', [channel.name]),
              onPressed: () =>
                  pickFolders(context, MediaKind.live, channel.streamId),
            ),
            AppIconButton(
              icon: Icons.event_note_rounded,
              label: tr('Programm von {0}', [channel.name]),
              onPressed: () => openChannelProgram(context, channel),
            ),
          ],
          ?handle,
        ],
      ),
    );
  }
}

class _Texts extends StatelessWidget {
  const _Texts(this.channel, this.program);

  final Channel channel;
  final EpgProgram? program;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      // Lange Namen laufen durch, solange der Sender angewählt ist.
      MarqueeText(
        channel.name,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      if (program case final program?)
        Text(
          program.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
        ),
    ],
  );
}
