import '../../core/l10n/l10n.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform/device.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/focus_column.dart';
import '../../core/widgets/glass.dart';
import '../../core/widgets/message_view.dart';
import '../../data/database/app_database.dart';
import '../../data/providers.dart';
import '../catalog/catalog_providers.dart';
import '../catalog/category_list.dart';
import '../favorites/folder_reorder.dart';
import '../multiview/multiview_screen.dart';
import '../player/playback.dart';
import '../settings/preferences.dart';
import '../player/player_engine.dart';
import '../player/player_settings.dart';
import 'channel_tile.dart';
import 'live_preview.dart';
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

  /// Multiview und Suche in der Kopfzeile, von jeder Spalte nach oben.
  final _header = FocusColumnController();

  /// Aus dieser Spalte ging es nach oben, dorthin führt "unten" zurück.
  FocusColumnController? _below;
  final _highlighted = ValueNotifier<Channel?>(null);
  final _search = TextEditingController();
  late final AppLifecycleListener _lifecycle;

  /// Vorschau im Detailbereich. Viele Anbieter erlauben nur eine Verbindung,
  /// deshalb gibt es höchstens eine und sie endet mit dem Vollbild.
  PlayerEngine? _engine;
  Channel? _previewed;

  /// Der Fokus soll in die Senderliste springen, sobald sie geladen ist.
  bool _enterPending = true;

  /// Am Fernseher beginnt Live-TV immer bei "Alle Sender": Die Auswahl steht
  /// darauf und der Fokus liegt in der ersten Spalte.
  bool _startAtAll = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onHide: _stopPreview);
    FocusManager.instance.addListener(_rememberColumn);
    if (!ref.read(isTvProvider)) return;
    _startAtAll = true;
    _enterPending = false;
    // Erst wenn die übliche Vorauswahl steht, sonst überschriebe sie diese.
    late final ProviderSubscription<AsyncValue<CatalogFilter>> filter;
    var done = false;
    filter = ref.listenManual(catalogFilterProvider(MediaKind.live), (_, next) {
      if (done || next.value == null) return;
      done = true;
      scheduleMicrotask(() {
        if (!mounted) return;
        ref
            .read(catalogFilterProvider(MediaKind.live).notifier)
            .select(const AllItems());
        filter.close();
      });
    }, fireImmediately: true);
  }

  /// Setzt den Fokus auf "Alle Sender", sobald die Spalte aufgebaut ist.
  void _focusAllChannels() {
    final filter = ref.watch(catalogFilterProvider(MediaKind.live)).value;
    final categories = ref.watch(categoriesProvider(MediaKind.live));
    if (!_startAtAll || filter is! AllItems || !categories.hasValue) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _startAtAll && _categories.enter()) _startAtAll = false;
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    FocusManager.instance.removeListener(_rememberColumn);
    final engine = _engine;
    if (engine != null) unawaited(engine.dispose());
    _categories.dispose();
    _channels.dispose();
    _details.dispose();
    _header.dispose();
    _highlighted.dispose();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _stopPreview() {
    final engine = _engine;
    if (engine == null) return;
    _engine = null;
    _previewed = null;
    unawaited(engine.dispose());
    if (mounted) setState(() {});
  }

  /// Lädt eine Kategorie, ohne dass der Fokus in die Senderliste springt: Man
  /// blättert noch durch die Kategorien.
  void _load(CatalogFilter filter) {
    ref.read(catalogFilterProvider(MediaKind.live).notifier).select(filter);
    setState(() {});
  }

  void _select(CatalogFilter filter) {
    _enterPending = true;
    ref.read(catalogFilterProvider(MediaKind.live).notifier).select(filter);
    // Bei bereits geladener Liste meldet sich der Provider nicht noch einmal.
    setState(() {});
  }

  final _scroll = ScrollController();

  /// Die Sender, die die Liste gerade zeigt.
  List<Channel> _shown = const [];

  /// Bringt den Sender in die Mitte der Liste und setzt den Fokus darauf.
  void _focusChannel(Channel channel) {
    final index = _shown.indexWhere((e) => e.streamId == channel.streamId);
    if (index < 0 || !_scroll.hasClients) return;
    final position = _scroll.position;
    _scroll.jumpTo(
      (index * ChannelTile.height -
              (position.viewportDimension - ChannelTile.height) / 2)
          .clamp(0.0, position.maxScrollExtent),
    );
    // Die Zeile ist erst nach dem nächsten Bild aufgebaut.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _channels.enterWhere(
        (node) =>
            node.context
                ?.findAncestorWidgetOfExactType<ChannelTile>()
                ?.channel
                .streamId ==
            channel.streamId,
      );
    });
  }

  void _onChannelsShown(List<Channel> channels) {
    _shown = channels;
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

  Future<void> _preview(Channel channel) async {
    final session = ref.read(sessionProvider).value;
    if (session == null) return;
    final settings =
        ref.read(playerSettingsProvider).value ?? const PlayerSettings();
    final engine = _engine ??= ref.read(playerEngineProvider)(settings);
    setState(() => _previewed = channel);
    unawaited(engine.setVolume(settings.volume));
    await engine.open(
      session.credentials.liveUri(
        channel.streamId,
        extension: settings.liveFormat.extension,
      ),
      settings,
    );
  }

  /// Erst tippen startet die Vorschau, nochmal tippen das Vollbild.
  void _open(Channel channel, EpgProgram? program, {required bool preview}) {
    if (preview && _previewed?.streamId != channel.streamId) {
      unawaited(_preview(channel));
      return;
    }
    _fullscreen(channel, program);
  }

  void _fullscreen(Channel channel, [EpgProgram? program]) {
    // Lief eine Vorschau, soll sie nach dem Zurückkehren weiterlaufen.
    final hadPreview = _previewed != null;
    // Der Player übernimmt die laufende Vorschau samt Verbindung.
    final adopted = _previewed?.streamId == channel.streamId ? _engine : null;
    if (adopted != null) {
      _engine = null;
      _previewed = null;
      setState(() {});
    } else {
      _stopPreview();
    }
    unawaited(_watch(channel, program, adopted, resume: hadPreview));
  }

  Future<void> _watch(
    Channel channel,
    EpgProgram? program,
    PlayerEngine? adopted, {
    required bool resume,
  }) async {
    var watched = channel;
    await ref.playLive(
      context,
      channel,
      program: program,
      adopted: adopted,
      onZap: (other) => watched = other,
      // Lief eine Vorschau, läuft sie nach dem Verkleinern weiter.
      release: resume ? (engine) => _resumePreview(engine, watched) : null,
    );
    // Am Fernseher steht die Markierung noch auf dem Sender, mit dem es
    // losging. Sie gehört auf den, den man zuletzt gesehen hat.
    final last = watched;
    if (ref.read(isTvProvider) && last.streamId != channel.streamId) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (mounted) _focusChannel(last);
    }
  }

  /// Der Player gibt seine laufende Wiedergabe zurück. Sie wird wieder zur
  /// Vorschau, ohne neu zu verbinden: Viele Anbieter erlauben nur eine
  /// Verbindung, ein Neustart bräuchte Zeit und könnte scheitern.
  bool _resumePreview(PlayerEngine engine, Channel channel) {
    if (!mounted || _engine != null) return false;
    _engine = engine;
    _previewed = channel;
    unawaited(engine.play());
    // Der Player wird gerade abgebaut, die Oberfläche ist gesperrt.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() {});
    });
    return true;
  }

  void _rememberColumn() {
    for (final column in [_categories, _channels, _details]) {
      if (column.hasFocus) _below = column;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isTv = ref.watch(isTvProvider);
    if (isTv) _focusAllChannels();
    return AppPage(
      title: 'Live-TV',
      trailing: FocusColumn(
        controller: _header,
        down: () => _below ?? _channels,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            AppIconButton(
              icon: Icons.grid_view_rounded,
              label: 'Multiview',
              bordered: true,
              onPressed: () {
                _stopPreview();
                unawaited(openMultiview(context, first: _highlighted.value));
              },
            ),
            if (MediaQuery.sizeOf(context).width >= 600)
              SizedBox(
                width: 280,
                child: AppTextField(
                  controller: _search,
                  label: tr('Sender suchen'),
                  hint: tr('Sender suchen …'),
                  icon: Icons.search_rounded,
                  textInputAction: TextInputAction.search,
                  onChanged: (value) => setState(() => _query = value.trim()),
                  onSubmitted: () => _channels.enter(toFirst: true),
                ),
              ),
          ],
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final showCategories = constraints.maxWidth >= 600;
          final showDetails = constraints.maxWidth >= 820;
          final list = _ChannelList(
            highlighted: _highlighted,
            showActions: !isTv || !showDetails,
            query: _query,
            onShown: _onChannelsShown,
            scroll: _scroll,
            onOpen: (channel, program) =>
                _open(channel, program, preview: showDetails),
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
                // Lange Anbieter-Kategorien sollen lesbar bleiben.
                width: showDetails
                    ? (constraints.maxWidth * 0.24).clamp(260.0, 360.0)
                    : (constraints.maxWidth * 0.32).clamp(220.0, 300.0),
                child: GlassPanel(
                  child: FocusColumn(
                    controller: _categories,
                    right: _channels,
                    up: _header,
                    child: CategoryList(
                      kind: MediaKind.live,
                      onSelected: _select,
                      // Nach den Einstellungen bleibt der Fokus links oder
                      // springt in die Senderliste.
                      onDwell:
                          (ref
                                  .watch(appPreferencesProvider)
                                  .value
                                  ?.dwellEntersList ??
                              false)
                          ? _select
                          : _load,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: GlassPanel(
                  child: FocusColumn(
                    controller: _channels,
                    left: _categories,
                    right: _details,
                    up: _header,
                    child: list,
                  ),
                ),
              ),
              if (showDetails) ...[
                const SizedBox(width: 12),
                SizedBox(
                  width: constraints.maxWidth * 0.36,
                  child: GlassPanel(
                    outline: AppGradients.outlineBrand,
                    child: FocusColumn(
                      controller: _details,
                      left: _channels,
                      up: _header,
                      child: ValueListenableBuilder(
                        valueListenable: _highlighted,
                        // Am Fernseher folgen die Angaben dem Fokus, so sieht
                        // man beim Zappen, was anderswo läuft. Sonst gehören
                        // sie während der Vorschau zum laufenden Sender.
                        builder: (context, highlighted, _) =>
                            (isTv ? highlighted : _previewed ?? highlighted) ==
                                null
                            ? const SizedBox()
                            : LiveDetails(
                                channel: (isTv
                                    ? highlighted
                                    : _previewed ?? highlighted)!,
                                engine: _engine,
                                previewed: _previewed,
                                showActions: isTv,
                                onFullscreen: () {
                                  if (_previewed case final previewed?) {
                                    _fullscreen(previewed);
                                  }
                                },
                              ),
                      ),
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
    required this.query,
    required this.onShown,
    required this.scroll,
    required this.onOpen,
  });

  final ValueNotifier<Channel?> highlighted;
  final bool showActions;
  final String query;

  /// Nach jedem Aufbau, die Zeilen sind dann anwählbar.
  final ValueChanged<List<Channel>> onShown;
  final ScrollController scroll;
  final void Function(Channel channel, EpgProgram? program) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(catalogFilterProvider(MediaKind.live)).value;
    if (filter == null) return const SizedBox();
    final channels = ref.watch(channelsProvider(filter));
    if (channels.hasError) {
      return MessageView(
        tr('Die Sender konnten nicht geladen werden.'),
        icon: Icons.error_outline_rounded,
        onRetry: () => ref.invalidate(channelsProvider(filter)),
      );
    }
    final all = channels.value;
    if (all == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final needle = query.toLowerCase();
    final items = needle.isEmpty
        ? all
        : [
            for (final channel in all)
              if (channel.name.toLowerCase().contains(needle)) channel,
          ];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) onShown(items);
    });
    if (items.isEmpty) {
      return MessageView(
        needle.isNotEmpty
            ? tr('Kein Sender passt zur Suche.')
            : filter is FavoriteItems
            ? tr('Noch keine Favoriten. Markiere Sender mit dem Herz.')
            : tr('Hier gibt es keine Sender.'),
        icon: Icons.tv_off_rounded,
      );
    }
    final folderId = needle.isEmpty
        ? ref.watch(reorderFolderProvider(MediaKind.live))
        : null;
    if (folderId != null) {
      final shown = [for (final channel in items) channel.streamId];
      return ReorderableListView.builder(
        scrollController: scroll,
        key: ValueKey(filter),
        padding: const EdgeInsets.symmetric(vertical: 4),
        itemExtent: ChannelTile.height,
        itemCount: items.length,
        buildDefaultDragHandles: false,
        onReorderItem: (oldIndex, newIndex) {
          if (newIndex == oldIndex) return;
          unawaited(
            ref.placeInFolder(
              folderId,
              MediaKind.live,
              shown[oldIndex],
              newIndex,
              shown,
            ),
          );
        },
        itemBuilder: (context, index) {
          final channel = items[index];
          return ChannelTile(
            channel,
            key: ValueKey(channel.streamId),
            number: index + 1,
            showActions: showActions,
            onHighlight: () => highlighted.value = channel,
            onOpen: (program) => onOpen(channel, program),
            handle: ReorderableDragStartListener(
              index: index,
              child: const DragHandleIcon(),
            ),
          );
        },
      );
    }
    return ListView.builder(
      controller: scroll,
      // Jede Kategorie beginnt oben.
      key: ValueKey((filter, needle)),
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemExtent: ChannelTile.height,
      itemCount: items.length,
      itemBuilder: (context, index) {
        final channel = items[index];
        return ChannelTile(
          channel,
          key: ValueKey(channel.streamId),
          number: channel.number ?? index + 1,
          showActions: showActions,
          onHighlight: () => highlighted.value = channel,
          onOpen: (program) => onOpen(channel, program),
        );
      },
    );
  }
}
