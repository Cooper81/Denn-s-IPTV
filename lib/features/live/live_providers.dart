import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/database/app_database.dart';
import '../../data/repositories/epg_repository.dart';
import '../../data/repositories/folder_repository.dart';
import '../catalog/catalog_providers.dart';

final channelsProvider = FutureProvider.autoDispose
    .family<List<Channel>, CatalogFilter>((ref, filter) async {
      ref.watch(catalogRevisionProvider);
      final catalog = ref.watch(currentSessionProvider)?.catalog;
      if (catalog == null) return const [];
      switch (filter) {
        case AllItems():
          return catalog.channels();
        case CategoryItems(:final categoryId):
          return catalog.channels(categoryId: categoryId);
        case FolderItems(:final folderId):
          final folders = await ref.watch(foldersProvider.future);
          final folder = folders.where((f) => f.id == folderId).firstOrNull;
          if (folder == null) return const [];
          final channels = await catalog.channels(
            ids: folder.idsOf(MediaKind.live),
          );
          return folder.arranged(channels, MediaKind.live, (c) => c.streamId);
        case FavoriteItems():
          final ids = await ref.watch(
            favoriteIdsProvider(MediaKind.live).future,
          );
          // Nach dem Anordnen meldet sich dieser Provider.
          await ref.watch(foldersProvider.future);
          final order = await ref
              .read(folderRepositoryProvider)
              ?.favoriteOrder(MediaKind.live);
          return inOrder(
            await catalog.channels(ids: ids),
            order ?? const [],
            (c) => c.streamId,
          );
      }
    });

/// Aktuelle Zeit, aktualisiert zu jeder vollen Minute. Treibt Fortschritts-
/// balken und den Wechsel zur nächsten Sendung an.
final currentMinuteProvider =
    NotifierProvider.autoDispose<CurrentMinute, DateTime>(CurrentMinute.new);

class CurrentMinute extends Notifier<DateTime> {
  @override
  DateTime build() {
    final now = DateTime.now();
    final timer = Timer(Duration(seconds: 60 - now.second), ref.invalidateSelf);
    ref.onDispose(timer.cancel);
    return now;
  }
}

/// Wartezeit, bevor für eine Zeile der Server gefragt wird. Wer schnell
/// scrollt, löst so keine Anfragen für übersprungene Sender aus.
const _settleTime = Duration(milliseconds: 300);

final nowNextProvider = StreamProvider.autoDispose.family<NowNext, Channel>((
  ref,
  channel,
) async* {
  ref.watch(currentMinuteProvider);
  final epg = ref.watch(currentSessionProvider)?.epg;
  if (epg == null) return;
  final stored = await epg.storedNowNext(channel);
  yield stored;
  if (stored.isComplete) return;
  await Future<void>.delayed(_settleTime);
  if (ref.mounted) yield await epg.nowNext(channel);
});

class ProgramRange {
  const ProgramRange(this.channel, this.from, this.to);

  final Channel channel;
  final DateTime from;
  final DateTime to;

  @override
  bool operator ==(Object other) =>
      other is ProgramRange &&
      other.channel == channel &&
      other.from == from &&
      other.to == to;

  @override
  int get hashCode => Object.hash(channel, from, to);
}

/// Alle Sendungen eines Senders im Zeitraum.
final programsProvider = FutureProvider.autoDispose
    .family<List<EpgProgram>, ProgramRange>((ref, range) async {
      final epg = ref.watch(currentSessionProvider)?.epg;
      if (epg == null) return const [];
      await Future<void>.delayed(_settleTime);
      if (!ref.mounted) return const [];
      return epg.programs(range.channel, from: range.from, to: range.to);
    });
