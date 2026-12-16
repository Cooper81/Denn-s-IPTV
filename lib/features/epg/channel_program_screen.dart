import '../../core/l10n/l10n.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/time_text.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/focus_card.dart';
import '../../core/widgets/focus_column.dart';
import '../../core/widgets/message_view.dart';
import '../../data/database/app_database.dart';
import '../../data/repositories/program_access.dart';
import '../../data/xtream/xtream_exception.dart';
import '../live/live_providers.dart';
import 'program_dialog.dart';
import 'program_progress.dart';

Future<void> openChannelProgram(BuildContext context, Channel channel) =>
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => ChannelProgramScreen(channel)),
    );

/// Programm eines Senders nach Tagen, vergangene Sendungen als Catch-up.
class ChannelProgramScreen extends ConsumerStatefulWidget {
  const ChannelProgramScreen(this.channel, {super.key});

  final Channel channel;

  @override
  ConsumerState<ChannelProgramScreen> createState() =>
      _ChannelProgramScreenState();
}

class _ChannelProgramScreenState extends ConsumerState<ChannelProgramScreen> {
  final _days = FocusColumnController();
  final _programs = FocusColumnController();

  /// Fest für die Lebensdauer des Screens, sonst würde ständig neu geladen.
  late final _range = ProgramRange(
    widget.channel,
    dayOf(DateTime.now(), -widget.channel.archiveDays.clamp(1, 30)),
    dayOf(DateTime.now(), 14),
  );
  late DateTime _day = dayOf(DateTime.now());

  @override
  void dispose() {
    _days.dispose();
    _programs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = programsProvider(_range);
    final programs = ref.watch(provider);
    return AppPage(
      title: widget.channel.name,
      child: switch (programs) {
        AsyncValue(:final error?) => MessageView(
          error is XtreamException
              ? tr(error.message)
              : tr('Das Programm konnte nicht geladen werden.'),
          icon: Icons.error_outline_rounded,
          onRetry: () => ref.invalidate(provider),
        ),
        AsyncValue(value: final items?) when items.isEmpty => MessageView(
          tr('Für diesen Sender gibt es keine Programmdaten.'),
          icon: Icons.event_busy_rounded,
        ),
        AsyncValue(value: final items?) => _buildContent(items),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  Widget _buildContent(List<EpgProgram> programs) {
    final byDay = <DateTime, List<EpgProgram>>{};
    for (final program in programs) {
      (byDay[dayOf(program.start)] ??= []).add(program);
    }
    final days = byDay.keys.toList()..sort();
    final day = byDay.containsKey(_day)
        ? _day
        : days.lastWhere((d) => d.isBefore(_day), orElse: () => days.first);
    final wide = MediaQuery.sizeOf(context).width >= 600;

    Widget dayButton(DateTime d) => ColumnEntry(
      isEntry: d == day,
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: FocusCard(
          focusedScale: 1.02,
          borderRadius: const BorderRadius.all(Radius.circular(12)),
          color: d == day ? AppColors.accent : AppColors.surface,
          onTap: () => setState(() => _day = d),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Center(
              widthFactor: wide ? null : 1,
              child: Text(
                dayText(d),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
      ),
    );

    final dayList = _DayList(
      vertical: wide,
      selectedIndex: days.indexOf(day),
      children: [for (final d in days) dayButton(d)],
    );
    final list = _ProgramList(widget.channel, byDay[day]!, key: ValueKey(day));
    if (!wide) {
      return Column(
        children: [
          SizedBox(height: 54, child: dayList),
          const SizedBox(height: 8),
          Expanded(child: list),
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 150,
          child: FocusColumn(
            controller: _days,
            right: _programs,
            child: dayList,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FocusColumn(controller: _programs, left: _days, child: list),
        ),
      ],
    );
  }
}

/// Tage als Spalte oder Leiste, beim Öffnen ist der gewählte Tag sichtbar.
class _DayList extends StatefulWidget {
  const _DayList({
    required this.vertical,
    required this.selectedIndex,
    required this.children,
  });

  final bool vertical;
  final int selectedIndex;
  final List<Widget> children;

  @override
  State<_DayList> createState() => _DayListState();
}

class _DayListState extends State<_DayList> {
  late final double _extent = widget.vertical ? 54 : 110;
  late final _scroll = ScrollController(
    initialScrollOffset: widget.selectedIndex > 1
        ? (widget.selectedIndex - 1) * _extent
        : 0,
  );

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(
    controller: _scroll,
    scrollDirection: widget.vertical ? Axis.vertical : Axis.horizontal,
    itemExtent: _extent,
    children: widget.children,
  );
}

class _ProgramList extends ConsumerStatefulWidget {
  const _ProgramList(this.channel, this.programs, {super.key});

  final Channel channel;
  final List<EpgProgram> programs;

  @override
  ConsumerState<_ProgramList> createState() => _ProgramListState();
}

class _ProgramListState extends ConsumerState<_ProgramList> {
  static const _extent = 68.0;

  /// Laufende oder nächste Sendung, an vergangenen Tagen die erste.
  late final int _start = () {
    final now = DateTime.now();
    final index = widget.programs.indexWhere((p) => p.stop.isAfter(now));
    return index < 0 ? 0 : index;
  }();
  late final _scroll = ScrollController(
    initialScrollOffset: _start > 1 ? (_start - 1) * _extent : 0,
  );

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(currentMinuteProvider);
    return ListView.builder(
      controller: _scroll,
      itemExtent: _extent,
      itemCount: widget.programs.length,
      itemBuilder: (context, index) {
        final program = widget.programs[index];
        final isLive = program.isLiveAt(now);
        final playable = isLive || program.hasCatchUp(widget.channel, now);
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: FocusCard(
            autofocus: index == _start,
            focusedScale: 1.015,
            borderRadius: const BorderRadius.all(Radius.circular(12)),
            onTap: () => showProgram(context, ref, widget.channel, program),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  SizedBox(
                    width: 54,
                    child: Text(
                      timeText(program.start),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Expanded(
                    child: _buildTexts(program, now, playable: playable),
                  ),
                  if (playable) ...[
                    const SizedBox(width: 12),
                    Icon(
                      isLive ? Icons.play_arrow_rounded : Icons.history_rounded,
                      color: AppColors.accentBright,
                      semanticLabel: isLive
                          ? tr('Läuft gerade')
                          : tr('Im Archiv'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTexts(
    EpgProgram program,
    DateTime now, {
    required bool playable,
  }) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        program.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: playable || program.start.isAfter(now)
              ? AppColors.text
              : AppColors.textMuted,
        ),
      ),
      if (program.isLiveAt(now)) ...[
        const SizedBox(height: 6),
        ProgramProgress(program, now: now),
      ] else if (program.description case final text?)
        Text(
          text.replaceAll('\n', ' '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
        ),
    ],
  );
}
