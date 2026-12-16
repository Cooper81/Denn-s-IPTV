import '../../core/l10n/l10n.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_text_field.dart';
import '../../core/widgets/focus_card.dart';
import '../../data/database/app_database.dart';
import '../catalog/catalog_providers.dart';
import '../live/channel_logo.dart';
import '../live/live_providers.dart';

/// Wählt einen Sender aus der Liste, die gerade in Live-TV gewählt ist.
Future<Channel?> pickChannel(BuildContext context) => showDialog<Channel>(
  context: context,
  builder: (context) => const _ChannelPicker(),
);

class _ChannelPicker extends ConsumerStatefulWidget {
  const _ChannelPicker();

  @override
  ConsumerState<_ChannelPicker> createState() => _ChannelPickerState();
}

class _ChannelPickerState extends ConsumerState<_ChannelPicker> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(catalogFilterProvider(MediaKind.live)).value;
    final all = filter == null
        ? null
        : ref.watch(channelsProvider(filter)).value;
    final needle = _query.text.trim().toLowerCase();
    final items = all == null
        ? const <Channel>[]
        : [
            for (final channel in all)
              if (needle.isEmpty || channel.name.toLowerCase().contains(needle))
                channel,
          ];
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 560),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.all(8),
                child: Text(
                  tr('Sender wählen'),
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
              ),
              AppTextField(
                controller: _query,
                label: tr('Sender suchen'),
                icon: Icons.search_rounded,
                textInputAction: TextInputAction.search,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: all == null
                    ? const Center(child: CircularProgressIndicator())
                    : items.isEmpty
                    ? Center(
                        child: Text(
                          tr('Kein Sender gefunden.'),
                          style: TextStyle(color: AppColors.textMuted),
                        ),
                      )
                    : ListView.builder(
                        itemExtent: 60,
                        itemCount: items.length,
                        itemBuilder: (context, index) {
                          final channel = items[index];
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: FocusCard(
                              autofocus: index == 0 && needle.isEmpty,
                              focusedScale: 1.01,
                              borderRadius: const BorderRadius.all(
                                Radius.circular(12),
                              ),
                              color: AppColors.surfaceHigh,
                              onTap: () => Navigator.pop(context, channel),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 44,
                                      height: 32,
                                      padding: const EdgeInsets.all(3),
                                      decoration: const BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.all(
                                          Radius.circular(6),
                                        ),
                                      ),
                                      child: ChannelLogo(
                                        channel,
                                        width: 38,
                                        height: 26,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        channel.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
              const SizedBox(height: 8),
              AppButton(
                label: tr('Abbrechen'),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
