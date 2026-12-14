import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform/device.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/time_text.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/focus_column.dart';
import '../../core/widgets/message_view.dart';
import '../../data/database/app_database.dart';
import '../catalog/catalog_providers.dart';
import '../catalog/category_list.dart';
import '../epg/channel_program_screen.dart';
import '../epg/program_progress.dart';
import 'channel_logo.dart';
import 'channel_tile.dart';
import 'live_providers.dart';

Future<void> openLive(BuildContext context) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => const LiveScreen()),
);

class LiveScreen extends ConsumerStatefulWidget {
  const LiveScreen({super.key});

  @override
  ConsumerState<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends ConsumerState<LiveScreen> {
  final _categories = FocusColumnController();
  final _channels = FocusColumnController();
  final _details = FocusColumnController();
  final _highlighted = ValueNotifier<Channel?>(null);

  /// Der Fokus soll in die Senderliste springen, sobald sie geladen ist.
  bool _enterPending = true;

  @override
  void dispose() {
    _categories.dispose();
    _channels.dispose();
    _details.dispose();
    _highlighted.dispose();
    super.dispose();
  }

  void _select(CatalogFilter filter) {
    _enterPending = true;
    ref.read(catalogFilterProvider(MediaKind.live).notifier).select(filter);
    // Bei bereits geladener Liste meldet sich der Provider nicht noch einmal.
    setState(() {});
  }

  void _onChannelsShown(List<Channel> channels) {
    final current = _highlighted.value;
    if (current == null ||
        !channels.any((channel) => channel.streamId == current.streamId)) {
      _highlighted.value = channels.firstOrNull;
    }
    if (!_enterPending || channels.isEmpty) return;
    _enterPending = false;
    _highlighted.value = channels.first;
    _channels.enter(toFirst: true);
  }

  @override
  Widget build(BuildContext context) {
    final isTv = ref.watch(isTvProvider);
    return AppPage(
      title: 'Live-TV',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final showCategories = constraints.maxWidth >= 600;
          final showDetails = constraints.maxWidth >= 820;
          final list = _ChannelList(
            highlighted: _highlighted,
            showActions: !isTv || !showDetails,
            onShown: _onChannelsShown,
          );
          if (!showCategories) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const CategoryButton(MediaKind.live),
                const SizedBox(height: 8),
                Expanded(child: list),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: showDetails ? 220 : 190,
                child: FocusColumn(
                  controller: _categories,
                  right: _channels,
                  child: CategoryList(
                    kind: MediaKind.live,
                    onSelected: _select,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FocusColumn(
                  controller: _channels,
                  left: _categories,
                  right: _details,
                  child: list,
                ),
              ),
              if (showDetails) ...[
                const SizedBox(width: 12),
                SizedBox(
                  width: constraints.maxWidth * 0.3,
                  child: FocusColumn(
                    controller: _details,
                    left: _channels,
                    child: ValueListenableBuilder(
                      valueListenable: _highlighted,
                      builder: (context, channel, _) => channel == null
                          ? const SizedBox()
                          : _Details(channel, showActions: isTv),
                    ),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _ChannelList extends ConsumerWidget {
  const _ChannelList({
    required this.highlighted,
    required this.showActions,
    required this.onShown,
  });

  final ValueNotifier<Channel?> highlighted;
  final bool showActions;

  /// Nach jedem Aufbau, die Zeilen sind dann anwählbar.
  final ValueChanged<List<Channel>> onShown;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(catalogFilterProvider(MediaKind.live)).value;
    if (filter == null) return const SizedBox();
    final channels = ref.watch(channelsProvider(filter));
    if (channels.hasError) {
      return MessageView(
        'Die Sender konnten nicht geladen werden.',
        icon: Icons.error_outline_rounded,
        onRetry: () => ref.invalidate(channelsProvider(filter)),
      );
    }
    final items = channels.value;
    if (items == null) {
      return const Center(child: CircularProgressIndicator());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) onShown(items);
    });
    if (items.isEmpty) {
      return MessageView(
        filter is FavoriteItems
            ? 'Noch keine Favoriten. Markiere Sender mit dem Stern.'
            : 'Hier gibt es keine Sender.',
        icon: Icons.tv_off_rounded,
      );
    }
    return ListView.builder(
      // Jede Kategorie beginnt oben.
      key: ValueKey(filter),
      itemExtent: ChannelTile.height,
      itemCount: items.length,
      itemBuilder: (context, index) {
        final channel = items[index];
        return ChannelTile(
          channel,
          key: ValueKey(channel.streamId),
          showActions: showActions,
          onHighlight: () => highlighted.value = channel,
        );
      },
    );
  }
}

/// Laufende und nächste Sendung des gewählten Senders.
class _Details extends ConsumerWidget {
  const _Details(this.channel, {required this.showActions});

  final Channel channel;
  final bool showActions;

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
    const muted = TextStyle(color: AppColors.textMuted);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ChannelLogo(channel, width: 120, height: 64),
                const SizedBox(height: 12),
                Text(
                  channel.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                if (current != null) ...[
                  Text(
                    timeRangeText(current.start, current.stop),
                    style: muted,
                  ),
                  Text(
                    current.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ProgramProgress(current, now: now),
                  if (current.description case final text?) ...[
                    const SizedBox(height: 8),
                    Text(
                      text,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: muted,
                    ),
                  ],
                ] else if (next == null && !programs.isLoading)
                  const Text('Keine Programmdaten', style: muted),
                if (next != null) ...[
                  const SizedBox(height: 12),
                  Text('Danach · ${timeText(next.start)}', style: muted),
                  Text(
                    next.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        ),
        if (showActions)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                AppButton(
                  label: channel.archiveDays > 0
                      ? 'Programm & Archiv'
                      : 'Programm',
                  icon: Icons.event_note_rounded,
                  onPressed: () => openChannelProgram(context, channel),
                ),
                AppButton(
                  label: favorite ? 'Favorit entfernen' : 'Zu Favoriten',
                  icon: favorite
                      ? Icons.star_rounded
                      : Icons.star_border_rounded,
                  onPressed: () => unawaited(
                    ref.toggleFavorite(MediaKind.live, channel.streamId),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
