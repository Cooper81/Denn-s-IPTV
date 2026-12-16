import '../../core/l10n/l10n.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/time_text.dart';
import '../../core/widgets/app_button.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/message_view.dart';
import '../../data/database/app_database.dart';
import '../../data/repositories/program_access.dart';
import '../catalog/catalog_providers.dart';
import '../catalog/category_list.dart';
import '../live/channel_logo.dart';
import '../live/live_providers.dart';
import '../player/playback.dart';
import 'guide_slots.dart';
import 'program_dialog.dart';

Future<void> openGuide(BuildContext context) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => const GuideScreen()),
);

/// Programm aller Sender einer Kategorie als Zeitleiste.
class GuideScreen extends ConsumerStatefulWidget {
  const GuideScreen({super.key});

  @override
  ConsumerState<GuideScreen> createState() => _GuideScreenState();
}

class _GuideScreenState extends ConsumerState<GuideScreen> {
  static const _pastDays = 7;
  static const _futureDays = 7;

  late final DateTime _from = dayOf(DateTime.now(), -_pastDays);
  late final DateTime _to = dayOf(DateTime.now(), _futureDays + 1);

  /// Zeitpunkt am linken Rand.
  late DateTime _windowStart = floorToHalfHour(DateTime.now());

  void _showTime(DateTime time) => setState(() => _windowStart = _clamp(time));

  DateTime _clamp(DateTime time) {
    final latest = _to.subtract(const Duration(hours: 1));
    if (time.isBefore(_from)) return _from;
    return time.isAfter(latest) ? latest : time;
  }

  /// Gleiche Uhrzeit an einem anderen Tag.
  void _shiftDay(int days) {
    final t = _windowStart.toLocal();
    _showTime(DateTime(t.year, t.month, t.day + days, t.hour, t.minute));
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(catalogFilterProvider(MediaKind.live)).value;
    final channels = filter == null
        ? const AsyncLoading<List<Channel>>()
        : ref.watch(channelsProvider(filter));
    return AppPage(
      title: tr('TV-Guide'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Toolbar(
            day: _windowStart,
            onShiftDay: _shiftDay,
            onNow: () => _showTime(floorToHalfHour(DateTime.now())),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: switch (channels) {
              AsyncValue(hasError: true) => MessageView(
                tr('Die Sender konnten nicht geladen werden.'),
                icon: Icons.error_outline_rounded,
                onRetry: () => ref.invalidate(channelsProvider(filter!)),
              ),
              AsyncValue(value: final items?) when items.isEmpty => MessageView(
                filter is FavoriteItems
                    ? tr('Noch keine Favoriten.')
                    : tr('Hier gibt es keine Sender.'),
                icon: Icons.tv_off_rounded,
              ),
              AsyncValue(value: final items?) => _Grid(
                key: ValueKey(filter),
                channels: items,
                from: _from,
                to: _to,
                windowStart: _windowStart,
                onWindowChanged: _showTime,
              ),
              _ => const Center(child: CircularProgressIndicator()),
            },
          ),
        ],
      ),
    );
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.day,
    required this.onShiftDay,
    required this.onNow,
  });

  final DateTime day;
  final ValueChanged<int> onShiftDay;
  final VoidCallback onNow;

  @override
  Widget build(BuildContext context) {
    final days = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIconButton(
          icon: Icons.chevron_left_rounded,
          label: tr('Tag zurück'),
          onPressed: () => onShiftDay(-1),
        ),
        SizedBox(
          width: 88,
          child: Text(
            dayText(day),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        ),
        AppIconButton(
          icon: Icons.chevron_right_rounded,
          label: tr('Tag vor'),
          onPressed: () => onShiftDay(1),
        ),
        const SizedBox(width: 8),
        AppButton(label: tr('Jetzt'), onPressed: onNow),
      ],
    );
    if (MediaQuery.sizeOf(context).width < 600) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CategoryButton(MediaKind.live),
          const SizedBox(height: 8),
          days,
        ],
      );
    }
    return Row(
      children: [
        const Flexible(child: CategoryButton(MediaKind.live)),
        const SizedBox(width: 24),
        days,
      ],
    );
  }
}

/// Die Zeitleiste ist für den Fokus ein einziges Element mit eigenem Cursor.
/// Einzeln anwählbare Sendungen wären bei schnellem Blättern zu langsam und
/// beim Zeilenwechsel ginge die Uhrzeit verloren.
class _Grid extends ConsumerStatefulWidget {
  const _Grid({
    super.key,
    required this.channels,
    required this.from,
    required this.to,
    required this.windowStart,
    required this.onWindowChanged,
  });

  final List<Channel> channels;
  final DateTime from;
  final DateTime to;
  final DateTime windowStart;
  final ValueChanged<DateTime> onWindowChanged;

  @override
  ConsumerState<_Grid> createState() => _GridState();
}

class _GridState extends ConsumerState<_Grid> {
  static const _rowHeight = 60.0;

  final _focus = FocusNode(debugLabel: tr('TV-Guide'));
  final _scroll = ScrollController();
  int _row = 0;
  late DateTime _cursor = _initialCursor();

  /// Breite der Zeitleiste, aus dem letzten Layout.
  double _timeWidth = 1;
  double _pixelsPerMinute = 4;

  DateTime get _windowEnd => widget.windowStart.add(
    Duration(seconds: (_timeWidth / _pixelsPerMinute * 60).round()),
  );

  /// Die laufende Sendung, wenn sie sichtbar ist.
  DateTime _initialCursor() {
    final now = DateTime.now();
    final visible =
        !now.isBefore(widget.windowStart) &&
        now.difference(widget.windowStart) < const Duration(minutes: 30);
    return visible ? now : widget.windowStart;
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChange);
  }

  void _onFocusChange() => setState(() {});

  @override
  void didUpdateWidget(_Grid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_row >= widget.channels.length) _row = widget.channels.length - 1;
    // Nach Tageswechsel oder Ziehen mit der Maus wandert der Cursor mit.
    if (widget.windowStart != oldWidget.windowStart &&
        (_cursor.isBefore(widget.windowStart) ||
            !_cursor.isBefore(_windowEnd))) {
      _cursor = _initialCursor();
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  ProgramRange _rangeOf(Channel channel) =>
      ProgramRange(channel, widget.from, widget.to);

  List<GuideSlot> _slotsOf(Channel channel) => guideSlots(
    ref.read(programsProvider(_rangeOf(channel))).value ?? const [],
    widget.from,
    widget.to,
  );

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowUp:
        // Ganz oben geht es weiter zur Werkzeugleiste.
        if (_row == 0) return KeyEventResult.ignored;
        _moveRow(-1);
      case LogicalKeyboardKey.arrowDown:
        if (_row < widget.channels.length - 1) _moveRow(1);
      case LogicalKeyboardKey.arrowLeft:
        _moveTime(-1);
      case LogicalKeyboardKey.arrowRight:
        _moveTime(1);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _moveRow(int step) {
    setState(() => _row += step);
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    _scroll.jumpTo(
      (_row * _rowHeight - (position.viewportDimension - _rowHeight) / 2).clamp(
        0,
        position.maxScrollExtent,
      ),
    );
  }

  void _moveTime(int step) {
    final slots = _slotsOf(widget.channels[_row]);
    final current = slots.indexWhere((slot) => slot.contains(_cursor));
    if (current < 0) return;
    var window = widget.windowStart;

    // Bei langen Sendungen und Lücken seitenweise blättern, statt sie auf
    // einmal zu überspringen.
    const page = Duration(hours: 2);
    final earliest = window.subtract(page);
    final stay = step < 0 && slots[current].start.isBefore(earliest);
    final index = stay ? current : current + step;
    final target = index < 0 ? null : slots.elementAtOrNull(index);
    if (target == null) return;

    if (step < 0 && target.start.isBefore(window)) {
      window = floorToHalfHour(
        target.start.isBefore(earliest) ? earliest : target.start,
      );
    } else if (step > 0 &&
        target.start.isAfter(
          _windowEnd.subtract(const Duration(minutes: 30)),
        )) {
      window = floorToHalfHour(target.start);
    }
    final cursor = target.start.isBefore(window) ? window : target.start;
    setState(() => _cursor = cursor);
    if (window != widget.windowStart) widget.onWindowChanged(window);
  }

  void _activate() {
    final channel = widget.channels[_row];
    final slot = _slotsOf(channel)
        .where((slot) => slot.contains(_cursor))
        .firstOrNull;
    _open(channel, slot);
  }

  void _open(Channel channel, GuideSlot? slot) {
    final program = slot?.program;
    if (program != null) {
      unawaited(showProgram(context, ref, channel, program));
    } else if (slot == null || slot.contains(DateTime.now())) {
      // Ohne Programmdaten bleibt der laufende Sender.
      unawaited(ref.playLive(context, channel));
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(currentMinuteProvider);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 600;
        final channelWidth = wide ? 190.0 : 76.0;
        _pixelsPerMinute = wide ? 4 : 3.4;
        _timeWidth = math.max(1, constraints.maxWidth - channelWidth);
        final showCursor =
            _focus.hasFocus &&
            FocusManager.instance.highlightMode ==
                FocusHighlightMode.traditional;
        final nowOffset =
            now.difference(widget.windowStart).inSeconds /
            60 *
            _pixelsPerMinute;

        return Actions(
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                _activate();
                return null;
              },
            ),
          },
          child: Focus(
            focusNode: _focus,
            autofocus: true,
            onKeyEvent: _onKey,
            child: GestureDetector(
              onHorizontalDragUpdate: (details) => widget.onWindowChanged(
                widget.windowStart.subtract(
                  Duration(
                    milliseconds: (details.delta.dx / _pixelsPerMinute * 60000)
                        .round(),
                  ),
                ),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.only(left: channelWidth),
                    child: _Ruler(
                      start: widget.windowStart,
                      end: _windowEnd,
                      pixelsPerMinute: _pixelsPerMinute,
                    ),
                  ),
                  Expanded(
                    child: Stack(
                      children: [
                        ListView.builder(
                          controller: _scroll,
                          itemExtent: _rowHeight,
                          itemCount: widget.channels.length,
                          itemBuilder: (context, index) {
                            final channel = widget.channels[index];
                            return _Row(
                              key: ValueKey(channel.streamId),
                              channel: channel,
                              range: _rangeOf(channel),
                              channelWidth: channelWidth,
                              windowStart: widget.windowStart,
                              windowEnd: _windowEnd,
                              pixelsPerMinute: _pixelsPerMinute,
                              now: now,
                              cursor: showCursor && index == _row
                                  ? _cursor
                                  : null,
                              onTapChannel: () =>
                                  ref.playLive(context, channel),
                              onTapSlot: (slot) => _open(channel, slot),
                            );
                          },
                        ),
                        if (nowOffset >= 0 && nowOffset <= _timeWidth)
                          Positioned(
                            left: channelWidth + nowOffset,
                            top: 0,
                            bottom: 0,
                            width: 2,
                            child: const IgnorePointer(
                              child: ColoredBox(color: Color(0x99FF6B70)),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Uhrzeiten im Abstand von 30 Minuten.
class _Ruler extends StatelessWidget {
  const _Ruler({
    required this.start,
    required this.end,
    required this.pixelsPerMinute,
  });

  final DateTime start;
  final DateTime end;
  final double pixelsPerMinute;

  @override
  Widget build(BuildContext context) {
    const step = Duration(minutes: 30);
    return SizedBox(
      height: 28,
      child: ClipRect(
        child: Stack(
          children: [
            for (
              var time = floorToHalfHour(start);
              time.isBefore(end);
              time = time.add(step)
            )
              Positioned(
                left:
                    time.difference(start).inSeconds / 60 * pixelsPerMinute + 6,
                child: Text(
                  timeText(time),
                  style: const TextStyle(color: AppColors.textMuted),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Row extends ConsumerWidget {
  const _Row({
    super.key,
    required this.channel,
    required this.range,
    required this.channelWidth,
    required this.windowStart,
    required this.windowEnd,
    required this.pixelsPerMinute,
    required this.now,
    required this.cursor,
    required this.onTapChannel,
    required this.onTapSlot,
  });

  final Channel channel;
  final ProgramRange range;
  final double channelWidth;
  final DateTime windowStart;
  final DateTime windowEnd;
  final double pixelsPerMinute;
  final DateTime now;

  /// Zeitpunkt des Cursors, `null` in allen anderen Zeilen.
  final DateTime? cursor;
  final VoidCallback onTapChannel;
  final ValueChanged<GuideSlot> onTapSlot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final programs = ref.watch(programsProvider(range));
    final slots = guideSlots(programs.value ?? const [], range.from, range.to)
        .where(
          (slot) =>
              slot.stop.isAfter(windowStart) && slot.start.isBefore(windowEnd),
        );
    return Row(
      children: [
        SizedBox(
          width: channelWidth,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTapChannel,
            child: Row(
              children: [
                const SizedBox(width: 6),
                ChannelLogo(
                  channel,
                  width: 62,
                  height: 36,
                  showName: channelWidth <= 100,
                ),
                if (channelWidth > 100) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      channel.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
        ),
        Expanded(
          child: ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [for (final slot in slots) _buildSlot(slot, programs)],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSlot(GuideSlot slot, AsyncValue<Object?> state) {
    double offset(DateTime time) =>
        time.difference(windowStart).inSeconds / 60 * pixelsPerMinute;

    // Auf den sichtbaren Teil begrenzt, damit der Titel immer lesbar bleibt.
    final left = math.max(0.0, offset(slot.start));
    final right = math.min(offset(windowEnd), offset(slot.stop));
    final program = slot.program;
    return Positioned(
      left: left,
      width: math.max(0, right - left),
      top: 0,
      bottom: 0,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onTapSlot(slot),
        child: _SlotCell(
          title:
              program?.title ??
              (state.isLoading && !state.hasValue
                  ? tr('Wird geladen …')
                  : tr('Keine Programmdaten')),
          time: program == null
              ? null
              : timeRangeText(program.start, program.stop),
          isLive: program?.isLiveAt(now) ?? false,
          isMuted: program == null || program.stop.isBefore(now),
          hasCatchUp: program?.hasCatchUp(channel, now) ?? false,
          selected: cursor != null && slot.contains(cursor!),
        ),
      ),
    );
  }
}

class _SlotCell extends StatelessWidget {
  const _SlotCell({
    required this.title,
    required this.time,
    required this.isLive,
    required this.isMuted,
    required this.hasCatchUp,
    required this.selected,
  });

  final String title;
  final String? time;
  final bool isLive;
  final bool isMuted;
  final bool hasCatchUp;
  final bool selected;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Container(
      margin: const EdgeInsets.all(2),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: isLive ? AppColors.surfaceHigh : AppColors.surface,
        borderRadius: const BorderRadius.all(Radius.circular(8)),
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: const BorderRadius.all(Radius.circular(8)),
        border: Border.all(
          color: selected ? Colors.white : Colors.transparent,
          width: 3,
        ),
      ),
      child: LayoutBuilder(
        // Für sehr kurze Sendungen reicht der Platz nicht einmal für ein Wort.
        builder: (context, constraints) => constraints.maxWidth < 24
            ? const SizedBox.expand()
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: isMuted && !hasCatchUp
                          ? AppColors.textMuted
                          : AppColors.text,
                    ),
                  ),
                  if (time case final time?)
                    Row(
                      children: [
                        if (hasCatchUp && constraints.maxWidth > 60) ...[
                          const Icon(
                            Icons.history_rounded,
                            size: 14,
                            color: AppColors.accentBright,
                          ),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(
                            time,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
      ),
    ),
  );
}
