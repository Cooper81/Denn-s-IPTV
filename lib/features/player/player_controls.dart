import '../../core/l10n/l10n.dart';

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/time_text.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/choice_dialog.dart';
import '../../core/widgets/focus_card.dart';
import '../../core/widgets/glass.dart';
import '../../data/database/app_database.dart';
import '../catalog/catalog_providers.dart';
import '../epg/program_progress.dart';
import '../live/channel_logo.dart';
import '../live/live_providers.dart';
import '../recordings/record_dialogs.dart';
import 'media_tracks.dart';
import 'playback_controller.dart';
import 'player_engine.dart';
import 'player_settings.dart';

String clockText(Duration time) {
  String two(int value) => value.toString().padLeft(2, '0');
  final rest =
      '${two(time.inMinutes.remainder(60))}:'
      '${two(time.inSeconds.remainder(60))}';
  return time.inHours > 0 ? '${time.inHours}:$rest' : rest;
}

const _muted = TextStyle(color: AppColors.textMuted, fontSize: 14);

/// Kopfzeile und Bedienleiste über dem Bild.
class PlayerControls extends ConsumerWidget {
  const PlayerControls({
    super.key,
    required this.controller,
    required this.engine,
    required this.firstButton,
    required this.isTv,
    required this.isDesktop,
    required this.isFullscreen,
    this.canToggleFullscreen = true,
    required this.onBack,
    required this.onStop,
    required this.onToggleFullscreen,
    required this.onToggleMute,
    required this.onInteraction,
    required this.onDialog,
  });

  final PlaybackController controller;
  final PlayerEngine engine;

  /// Hierhin springt der Fokus, wenn die Leiste mit der Fernbedienung
  /// geöffnet wird.
  final FocusNode firstButton;
  final bool isTv;
  final bool isDesktop;
  final bool isFullscreen;

  /// Der Knopf fehlt im Kiosk-Modus.
  final bool canToggleFullscreen;
  final VoidCallback onBack;

  /// Beendet die Wiedergabe und schließt den Player.
  final VoidCallback onStop;
  final VoidCallback onToggleFullscreen;
  final VoidCallback onToggleMute;

  /// Hält die Leiste länger offen.
  final VoidCallback onInteraction;

  /// Lässt die Leiste offen, solange eine Auswahl angezeigt wird.
  final Future<T?> Function<T>(Future<T?> Function() show) onDialog;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final channel = controller.request.channel;
    final padding = isTv
        ? const EdgeInsets.symmetric(horizontal: 48, vertical: 27)
        : const EdgeInsets.all(16);
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xCC000000), Color(0x00000000)],
            ),
          ),
          child: SafeArea(
            bottom: false,
            minimum: padding,
            child: _Header(
              controller: controller,
              onBack: isTv ? null : onBack,
            ),
          ),
        ),
        DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: [Color(0xE6000000), Color(0x00000000)],
            ),
          ),
          child: SafeArea(
            top: false,
            minimum: padding.copyWith(top: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (channel != null)
                  _NowNext(channel)
                else
                  _SeekBar(
                    controller: controller,
                    engine: engine,
                    onInteraction: onInteraction,
                  ),
                const SizedBox(height: 8),
                ValueListenableBuilder(
                  valueListenable: engine.tracks,
                  builder: (context, tracks, _) =>
                      _buildButtons(context, ref, tracks),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildButtons(
    BuildContext context,
    WidgetRef ref,
    MediaTracks tracks,
  ) {
    final channel = controller.request.channel;
    final settings = controller.settings;
    final isFavorite =
        channel != null &&
        (ref
                .watch(favoriteIdsProvider(MediaKind.live))
                .value
                ?.contains(channel.streamId) ??
            false);
    VoidCallback pick(Future<void> Function() action) =>
        () => unawaited(action());
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(6),
            child: Row(
              spacing: 8,
              children: [
                _ControlButton(
                  focusNode: firstButton,
                  icon: controller.isPaused
                      ? Icons.play_arrow_rounded
                      : Icons.pause_rounded,
                  label: controller.isPaused ? tr('Weiter') : tr('Pause'),
                  onTap: controller.togglePause,
                ),
                if (!controller.request.isLive)
                  _ControlButton(
                    icon: Icons.stop_rounded,
                    label: tr('Stopp'),
                    onTap: onStop,
                  ),
                if (controller.canZap && !isTv) ...[
                  _ControlButton(
                    icon: Icons.keyboard_arrow_down_rounded,
                    label: tr('Kanal −'),
                    onTap: () => controller.zap(-1),
                  ),
                  _ControlButton(
                    icon: Icons.keyboard_arrow_up_rounded,
                    label: tr('Kanal +'),
                    onTap: () => controller.zap(1),
                  ),
                ],
                if (controller.next != null)
                  _ControlButton(
                    icon: Icons.skip_next_rounded,
                    label: tr('Nächste'),
                    onTap: controller.playNext,
                  ),
                if (tracks.audio.length > 1)
                  _ControlButton(
                    icon: Icons.multitrack_audio_rounded,
                    label: tr('Ton'),
                    onTap: pick(() => _pickAudio(context, tracks)),
                  ),
                if (!controller.request.isLive)
                  _ControlButton(
                    icon: Icons.av_timer_rounded,
                    label: tr('Ton-Versatz'),
                    onTap: pick(() => _pickAudioDelay(context)),
                  ),
                if (tracks.subtitles.isNotEmpty)
                  _ControlButton(
                    icon: tracks.subtitleId == null
                        ? Icons.closed_caption_off_rounded
                        : Icons.closed_caption_rounded,
                    label: tr('Untertitel'),
                    onTap: pick(() => _pickSubtitle(context, tracks)),
                  ),
                _ControlButton(
                  icon: Icons.aspect_ratio_rounded,
                  label: tr(settings.format.label),
                  semanticLabel: tr('Bildformat: {0}', [
                    tr(settings.format.label),
                  ]),
                  onTap: pick(() => _pickFormat(context)),
                ),
                _ControlButton(
                  icon: Icons.memory_rounded,
                  label: 'Decoder',
                  onTap: pick(() => _pickDecoder(context)),
                ),
                if (!controller.request.isLive) ...[
                  _ControlButton(
                    icon: Icons.fast_forward_rounded,
                    label: 'Intro',
                    semanticLabel: tr('Intro überspringen, {0} Sekunden', [
                      settings.introSkipSeconds,
                    ]),
                    onTap: controller.skipIntro,
                  ),
                  _ControlButton(
                    icon: Icons.speed_rounded,
                    label: controller.speed == 1
                        ? tr('Tempo')
                        : '${_speedText(controller.speed)}×',
                    semanticLabel: tr('Wiedergabetempo'),
                    onTap: pick(() => _pickSpeed(context)),
                  ),
                ],
                if (channel != null && controller.request.isLive)
                  WhileRecording(
                    channel.streamId,
                    builder: (context, recording) => _ControlButton(
                      icon: recording
                          ? Icons.stop_circle_rounded
                          : Icons.fiber_manual_record_rounded,
                      label: recording
                          ? tr('Aufnahme beenden')
                          : tr('Aufnehmen'),
                      onTap: pick(
                        () => onDialog<void>(
                          () => toggleRecording(
                            context,
                            ref,
                            channel,
                            current: ref
                                .read(nowNextProvider(channel))
                                .value
                                ?.now,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (channel != null)
                  _ControlButton(
                    icon: isFavorite
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    label: tr('Favorit'),
                    onTap: () => unawaited(
                      ref.toggleFavorite(MediaKind.live, channel.streamId),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (isDesktop) ...[
          AppIconButton(
            icon: settings.volume == 0
                ? Icons.volume_off_rounded
                : Icons.volume_up_rounded,
            label: settings.volume == 0 ? tr('Ton an') : tr('Stumm'),
            onPressed: onToggleMute,
          ),
          SizedBox(
            width: 120,
            // Die Pfeiltasten gehören der Wiedergabe.
            child: ExcludeFocus(
              child: Slider(
                value: settings.volume,
                max: 100,
                onChanged: (value) {
                  onInteraction();
                  controller.setVolume(value);
                },
              ),
            ),
          ),
          if (canToggleFullscreen)
            AppIconButton(
              icon: isFullscreen
                  ? Icons.fullscreen_exit_rounded
                  : Icons.fullscreen_rounded,
              label: isFullscreen ? tr('Vollbild beenden') : tr('Vollbild'),
              onPressed: onToggleFullscreen,
            ),
        ],
      ],
    );
  }

  Future<void> _pickAudio(BuildContext context, MediaTracks tracks) async {
    final id = await onDialog(
      () => choose(
        context,
        title: tr('Tonspur'),
        selected: tracks.audioId ?? tracks.audio.first.id,
        options: {
          for (final (index, track) in tracks.audio.indexed)
            track.id: trackLabel(track, index + 1),
        },
      ),
    );
    if (id != null) controller.selectAudio(id);
  }

  Future<void> _pickSubtitle(BuildContext context, MediaTracks tracks) async {
    const off = '';
    final id = await onDialog(
      () => choose(
        context,
        title: tr('Untertitel'),
        selected: tracks.subtitleId ?? off,
        options: {
          off: tr('Aus'),
          for (final (index, track) in tracks.subtitles.indexed)
            track.id: trackLabel(track, index + 1),
        },
      ),
    );
    if (id != null) controller.selectSubtitle(id == off ? null : id);
  }

  Future<void> _pickFormat(BuildContext context) async {
    final format = await onDialog(
      () => choose(
        context,
        title: tr('Bildformat'),
        selected: controller.settings.format,
        options: {
          for (final format in PictureFormat.values) format: tr(format.label),
        },
      ),
    );
    if (format != null) controller.setFormat(format);
  }

  Future<void> _pickAudioDelay(BuildContext context) async {
    final delay = await onDialog(
      () => choose(
        context,
        title: tr('Ton-Versatz'),
        selected: engine.audioDelay.inMilliseconds,
        options: {
          for (final ms in const [
            -1000,
            -600,
            -400,
            -200,
            -100,
            0,
            100,
            200,
            400,
            600,
            1000,
          ])
            ms: ms == 0
                ? tr('Ohne Versatz')
                : ms < 0
                ? tr('Ton {0} ms früher', [-ms])
                : tr('Ton {0} ms später', [ms]),
        },
      ),
    );
    if (delay != null) {
      await engine.setAudioDelay(Duration(milliseconds: delay));
    }
  }

  static String _speedText(double speed) =>
      speed.toString().replaceAll(RegExp(r'\.0$'), '').replaceAll('.', ',');

  Future<void> _pickSpeed(BuildContext context) async {
    final speed = await onDialog(
      () => choose(
        context,
        title: tr('Wiedergabetempo'),
        selected: controller.speed,
        options: {
          for (final value in const [0.5, 0.75, 1.0, 1.25, 1.5, 2.0])
            value: value == 1 ? 'Normal' : '${_speedText(value)}×',
        },
      ),
    );
    if (speed != null) controller.setSpeed(speed);
  }

  Future<void> _pickDecoder(BuildContext context) async {
    final decoder = await onDialog(
      () => choose(
        context,
        title: 'Decoder',
        selected: controller.settings.decoder,
        options: {
          for (final decoder in VideoDecoder.values) decoder: tr(decoder.label),
        },
      ),
    );
    if (decoder != null) controller.setDecoder(decoder);
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.controller, required this.onBack});

  final PlaybackController controller;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final request = controller.request;
    final channel = request.channel;
    final number = channel?.number;
    return Row(
      spacing: 16,
      children: [
        if (onBack != null)
          AppIconButton(
            icon: Icons.arrow_back_rounded,
            label: tr('Zurück'),
            bordered: true,
            onPressed: onBack,
          ),
        if (channel != null)
          Container(
            padding: const EdgeInsets.all(4),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.all(Radius.circular(9)),
            ),
            child: ChannelLogo(channel, width: 56, height: 36),
          ),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                number == null || number <= 0
                    ? request.title
                    : '$number  ${request.title}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (channel == null && request.subtitle != null)
                Text(
                  request.subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _muted,
                ),
            ],
          ),
        ),
        if (request.isLive)
          const DecoratedBox(
            decoration: BoxDecoration(
              color: Color(0x33EF4444),
              borderRadius: BorderRadius.all(Radius.circular(14)),
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  Icon(Icons.circle, size: 9, color: AppColors.error),
                  Text(
                    'LIVE',
                    style: TextStyle(
                      color: AppColors.error,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1,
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

/// Laufende und nächste Sendung. Die Höhe bleibt gleich, damit die Knöpfe beim
/// Umschalten nicht springen.
class _NowNext extends ConsumerWidget {
  const _NowNext(this.channel);

  final Channel channel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final programs = ref.watch(nowNextProvider(channel));
    final now = ref.watch(currentMinuteProvider);
    final current = programs.value?.now;
    final next = programs.value?.next;
    return SizedBox(
      height: 96,
      child: GlassPanel(
        borderRadius: const BorderRadius.all(Radius.circular(18)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text(
              current?.title ??
                  (programs.isLoading ? '' : tr('Keine Programmdaten')),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: current == null
                  ? _muted
                  : const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            if (current != null) ...[
              Row(
                spacing: 12,
                children: [
                  Text(
                    timeRangeText(current.start, current.stop),
                    style: _muted,
                  ),
                  if (next != null)
                    Expanded(
                      child: Text(
                        tr('Danach: {0}', [next.title]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _muted,
                      ),
                    ),
                ],
              ),
              ProgramProgress(current, now: now),
            ],
          ],
        ),
      ),
    );
  }
}

class _SeekBar extends StatefulWidget {
  const _SeekBar({
    required this.controller,
    required this.engine,
    required this.onInteraction,
  });

  final PlaybackController controller;
  final PlayerEngine engine;
  final VoidCallback onInteraction;

  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  /// Stelle unter dem Finger, solange gezogen wird.
  double? _dragged;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.controller.position,
      widget.engine.duration,
      widget.engine.buffered,
    ]),
    builder: (context, _) {
      final duration = widget.engine.duration.value;
      final position = _dragged == null
          ? widget.controller.position.value
          : Duration(milliseconds: _dragged!.round());
      final total = duration.inMilliseconds.toDouble();
      double within(Duration time) =>
          time.inMilliseconds.toDouble().clamp(0, total);
      const style = TextStyle(
        fontSize: 15,
        fontFeatures: [FontFeature.tabularFigures()],
      );
      return Row(
        children: [
          const SizedBox(width: 6),
          Text(clockText(position), style: style),
          Expanded(
            child: total <= 0
                ? const SizedBox(height: 48)
                : ExcludeFocus(
                    child: Slider(
                      value: within(position),
                      secondaryTrackValue: within(widget.engine.buffered.value),
                      max: total,
                      activeColor: AppColors.violet,
                      inactiveColor: const Color(0x40FFFFFF),
                      secondaryActiveColor: const Color(0x66FFFFFF),
                      onChanged: (value) {
                        widget.onInteraction();
                        setState(() => _dragged = value);
                      },
                      onChangeEnd: (value) {
                        widget.controller.seekTo(
                          Duration(milliseconds: value.round()),
                        );
                        setState(() => _dragged = null);
                      },
                    ),
                  ),
          ),
          if (total > 0) Text(clockText(duration), style: style),
          const SizedBox(width: 6),
        ],
      );
    },
  );
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.semanticLabel,
    this.focusNode,
  });

  final IconData icon;
  final String label;
  final String? semanticLabel;
  final VoidCallback onTap;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => FocusCard(
    focusNode: focusNode,
    onTap: onTap,
    semanticLabel: semanticLabel,
    borderRadius: const BorderRadius.all(Radius.circular(18)),
    color: const Color(0xB3181A2B),
    child: SizedBox(
      width: 78,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 2,
          children: [
            Icon(icon, size: 24),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    ),
  );
}
