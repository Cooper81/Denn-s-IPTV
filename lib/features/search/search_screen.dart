import '../../core/l10n/l10n.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/focus_card.dart';
import '../../core/widgets/message_view.dart';
import '../../data/database/app_database.dart';
import '../../data/repositories/catalog_repository.dart';
import '../catalog/catalog_providers.dart';
import '../live/channel_logo.dart';
import '../player/playback.dart';
import '../vod/poster_card.dart';
import '../vod/vod_providers.dart';
import '../vod/vod_screen.dart';
import '../../core/widgets/marquee_text.dart';

Future<void> openSearch(BuildContext context) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => const SearchScreen()),
);

const _limit = 50;

final _searchProvider = FutureProvider.autoDispose
    .family<SearchResults, String>((ref, query) async {
      ref.watch(catalogRevisionProvider);
      final catalog = ref.watch(currentSessionProvider)?.catalog;
      return await catalog?.search(query, limitPerKind: _limit) ??
          const SearchResults();
    });

/// Durchsucht Sender, Filme und Serien schon während der Eingabe.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  /// Ein einzelner Buchstabe träfe fast alles.
  static const _minimumLength = 2;
  static const _delay = Duration(milliseconds: 250);

  final _input = TextEditingController();
  Timer? _timer;
  String _query = '';

  /// Bleibt stehen, bis neue Treffer da sind. Sonst flackert die Liste bei
  /// jedem Buchstaben.
  SearchResults? _shown;

  @override
  void initState() {
    super.initState();
    _input.addListener(_onInput);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _input.dispose();
    super.dispose();
  }

  void _onInput() {
    final query = _input.text.trim();
    _timer?.cancel();
    if (query == _query) return;
    _timer = Timer(_delay, () {
      if (mounted) setState(() => _query = query);
    });
  }

  @override
  Widget build(BuildContext context) => AppPage(
    title: tr('Suche'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: AppTextField(
              controller: _input,
              label: tr('Sender, Filme und Serien'),
              autofocus: true,
              textInputAction: TextInputAction.search,
            ),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(child: _buildResults()),
      ],
    ),
  );

  Widget _buildResults() {
    if (_query.length < _minimumLength) {
      _shown = null;
      return MessageView(
        tr('Gib mindestens zwei Buchstaben ein.'),
        icon: Icons.search_rounded,
      );
    }
    final state = ref.watch(_searchProvider(_query));
    if (state.hasError) {
      return MessageView(
        tr('Die Suche ist fehlgeschlagen.'),
        icon: Icons.error_outline_rounded,
      );
    }
    if (state.hasValue) _shown = state.value;
    final results = _shown;
    if (results == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (results.isEmpty) {
      return MessageView(
        tr('Nichts gefunden zu „{0}“.', [_query]),
        icon: Icons.search_off_rounded,
      );
    }
    // Alle Reihen sofort bauen, damit die Fernbedienung sie findet. Die
    // Einträge selbst entstehen erst beim Scrollen.
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (results.channels.isNotEmpty)
            _Section(
              title: tr('Sender'),
              count: results.channels.length,
              height: 76,
              itemWidth: 240,
              itemBuilder: (context, index) => _ChannelCard(
                results.channels[index],
                onTap: () => unawaited(
                  ref.playLive(
                    context,
                    results.channels[index],
                    lineup: results.channels,
                  ),
                ),
              ),
            ),
          for (final (title, items) in [
            (tr('Filme'), results.movies.map(VodItem.movie).toList()),
            (tr('Serien'), results.series.map(VodItem.series).toList()),
          ])
            if (items.isNotEmpty)
              _Section(
                title: title,
                count: items.length,
                height: 222,
                itemWidth: 126,
                itemBuilder: (context, index) => PosterCard(
                  items[index],
                  onTap: () => unawaited(openVodItem(context, items[index])),
                ),
              ),
        ],
      ),
    );
  }
}

/// Überschrift mit einer waagerecht scrollbaren Reihe.
class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.count,
    required this.height,
    required this.itemWidth,
    required this.itemBuilder,
  });

  final String title;
  final int count;
  final double height;
  final double itemWidth;
  final IndexedWidgetBuilder itemBuilder;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(left: 10, top: 4),
        child: Text.rich(
          TextSpan(
            text: title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            children: [
              TextSpan(
                // Mehr Treffer werden nicht geladen.
                text: '  ${count >= _limit ? '$_limit+' : count}',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
      SizedBox(
        // Platz für Fokusrahmen und Vergrößerung.
        height: height + 20,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          itemExtent: itemWidth + 12,
          itemCount: count,
          itemBuilder: (context, index) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
            child: itemBuilder(context, index),
          ),
        ),
      ),
    ],
  );
}

class _ChannelCard extends StatelessWidget {
  const _ChannelCard(this.channel, {required this.onTap});

  final Channel channel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => FocusCard(
    onTap: onTap,
    borderRadius: const BorderRadius.all(Radius.circular(12)),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        spacing: 12,
        children: [
          ChannelLogo(channel),
          Expanded(
            child: MarqueeText(
              channel.name,
              maxLines: 2,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    ),
  );
}
