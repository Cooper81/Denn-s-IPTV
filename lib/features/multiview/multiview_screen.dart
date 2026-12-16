import '../../core/l10n/l10n.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform/device.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/choice_dialog.dart';
import '../../core/widgets/focus_card.dart';
import '../../data/database/app_database.dart';
import '../../data/providers.dart';
import '../player/playback.dart';
import '../player/player_engine.dart';
import '../player/player_settings.dart';
import '../live/channel_logo.dart';
import 'channel_picker.dart';

Future<void> openMultiview(BuildContext context, {Channel? first}) =>
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => MultiviewScreen(first: first)),
    );

class _Slot {
  Channel? channel;
  PlayerEngine? engine;
}

/// Mehrere Sender gleichzeitig. Den Ton liefert nur das gewählte Bild.
///
/// Jedes Bild ist ein eigener Stream und eine eigene Verbindung. Auf dem
/// Fernseher sind deshalb nur zwei Bilder möglich.
class MultiviewScreen extends ConsumerStatefulWidget {
  const MultiviewScreen({super.key, this.first});

  final Channel? first;

  @override
  ConsumerState<MultiviewScreen> createState() => _MultiviewScreenState();
}

class _MultiviewScreenState extends ConsumerState<MultiviewScreen> {
  late final bool _isTv = ref.read(isTvProvider);
  late final AppLifecycleListener _lifecycle;
  late int _count = _isTv || _narrow ? 2 : 4;
  final _slots = [for (var i = 0; i < 4; i++) _Slot()];
  int _audio = 0;

  bool get _narrow =>
      (WidgetsBinding
                  .instance
                  .platformDispatcher
                  .views
                  .firstOrNull
                  ?.physicalSize
                  .width ??
              1000) /
          (WidgetsBinding
                  .instance
                  .platformDispatcher
                  .views
                  .firstOrNull
                  ?.devicePixelRatio ??
              1) <
      600;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: _stopAll,
      onShow: () => unawaited(_openAll()),
    );
    if (widget.first != null) {
      _slots[0].channel = widget.first;
      unawaited(_open(0));
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    for (final slot in _slots) {
      final engine = slot.engine;
      if (engine != null) unawaited(engine.dispose());
    }
    super.dispose();
  }

  PlayerSettings get _settings =>
      ref.read(playerSettingsProvider).value ?? const PlayerSettings();

  Future<void> _open(int index) async {
    final slot = _slots[index];
    final channel = slot.channel;
    final session = ref.read(sessionProvider).value;
    if (channel == null || session == null || !mounted) return;
    final settings = _settings;
    final engine = slot.engine ??= ref.read(playerEngineProvider)(settings);
    setState(() {});
    await engine.setVolume(index == _audio ? settings.volume : 0);
    await engine.open(
      session.credentials.liveUri(
        channel.streamId,
        extension: settings.liveFormat.extension,
      ),
      settings,
    );
  }

  Future<void> _openAll() async {
    for (var i = 0; i < _count; i++) {
      if (_slots[i].channel != null) await _open(i);
    }
  }

  void _stopAll() {
    for (final slot in _slots) {
      final engine = slot.engine;
      slot.engine = null;
      if (engine != null) unawaited(engine.dispose());
    }
    if (mounted) setState(() {});
  }

  void _clear(int index) {
    final slot = _slots[index];
    final engine = slot.engine;
    slot.engine = null;
    slot.channel = null;
    if (engine != null) unawaited(engine.dispose());
    setState(() {});
  }

  void _listen(int index) {
    final volume = _settings.volume;
    for (var i = 0; i < _slots.length; i++) {
      unawaited(
        _slots[i].engine?.setVolume(i == index ? volume : 0) ?? Future.value(),
      );
    }
    setState(() => _audio = index);
  }

  void _setCount(int count) {
    if (count == _count) return;
    // Überzählige Bilder enden, damit keine Verbindung unsichtbar weiterläuft.
    for (var i = count; i < _slots.length; i++) {
      if (_slots[i].channel != null) _clear(i);
    }
    if (_audio >= count) _audio = 0;
    setState(() => _count = count);
  }

  Future<void> _pick(int index) async {
    final channel = await pickChannel(context);
    if (channel == null || !mounted) return;
    _slots[index].channel = channel;
    await _open(index);
  }

  Future<void> _fullscreen(int index) async {
    final slot = _slots[index];
    final channel = slot.channel;
    final engine = slot.engine;
    if (channel == null || engine == null) return;
    // Der Player übernimmt dieses Bild, alle anderen enden vorerst.
    slot.engine = null;
    for (var i = 0; i < _slots.length; i++) {
      final other = _slots[i].engine;
      _slots[i].engine = null;
      if (other != null) unawaited(other.dispose());
    }
    setState(() {});
    await engine.setVolume(_settings.volume);
    if (!mounted) return;
    await ref.playLive(context, channel, adopted: engine);
    if (mounted) await _openAll();
  }

  Future<void> _menu(int index) async {
    final channel = _slots[index].channel;
    if (channel == null) return _pick(index);
    const listen = 'listen';
    const full = 'full';
    const change = 'change';
    const remove = 'remove';
    final action = await choose<String>(
      context,
      title: channel.name,
      selected: index == _audio ? full : listen,
      options: {
        if (index != _audio) listen: tr('Ton von diesem Bild'),
        full: tr('Vollbild'),
        change: tr('Anderer Sender'),
        remove: tr('Bild entfernen'),
      },
    );
    switch (action) {
      case listen:
        _listen(index);
      case full:
        await _fullscreen(index);
      case change:
        await _pick(index);
      case remove:
        _clear(index);
    }
  }

  @override
  Widget build(BuildContext context) => AppPage(
    title: 'Multiview',
    trailing: _isTv
        ? null
        : AppButton(
            label: _count == 2 ? tr('4 Bilder') : tr('2 Bilder'),
            icon: Icons.grid_view_rounded,
            onPressed: () => _setCount(_count == 2 ? 4 : 2),
          ),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final vertical = constraints.maxWidth < 600 && _count == 2;
        Widget tile(int i) => Expanded(
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: _Tile(
              slot: _slots[i],
              listening: i == _audio,
              autofocus: i == 0,
              onTap: () => unawaited(_menu(i)),
            ),
          ),
        );
        if (_count == 2) {
          final tiles = [tile(0), tile(1)];
          return vertical ? Column(children: tiles) : Row(children: tiles);
        }
        return Column(
          children: [
            Expanded(child: Row(children: [tile(0), tile(1)])),
            Expanded(child: Row(children: [tile(2), tile(3)])),
          ],
        );
      },
    ),
  );
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.slot,
    required this.listening,
    required this.autofocus,
    required this.onTap,
  });

  final _Slot slot;
  final bool listening;
  final bool autofocus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final channel = slot.channel;
    final engine = slot.engine;
    return FocusCard(
      autofocus: autofocus,
      focusedScale: 1.01,
      fillOnFocus: false,
      borderRadius: const BorderRadius.all(Radius.circular(14)),
      onTap: onTap,
      semanticLabel: channel == null
          ? tr('Bild leer, Sender wählen')
          : channel.name,
      child: ClipRRect(
        borderRadius: const BorderRadius.all(Radius.circular(12)),
        child: ColoredBox(
          color: Colors.black,
          child: channel == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      Icon(
                        Icons.add_circle_outline_rounded,
                        size: 40,
                        color: AppColors.textMuted,
                      ),
                      Text(
                        tr('Sender wählen'),
                        style: TextStyle(color: AppColors.textMuted),
                      ),
                    ],
                  ),
                )
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    if (engine != null) engine.buildVideo(BoxFit.contain),
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: 8,
                      child: DecoratedBox(
                        decoration: const BoxDecoration(
                          color: Color(0xB3000000),
                          borderRadius: BorderRadius.all(Radius.circular(10)),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 28,
                                height: 20,
                                child: ChannelLogo(
                                  channel,
                                  width: 28,
                                  height: 20,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  channel.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                              Icon(
                                listening
                                    ? Icons.volume_up_rounded
                                    : Icons.volume_off_rounded,
                                size: 18,
                                color: listening
                                    ? AppColors.cyan
                                    : AppColors.textMuted,
                                semanticLabel: listening
                                    ? tr('Ton an')
                                    : tr('Ton aus'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
