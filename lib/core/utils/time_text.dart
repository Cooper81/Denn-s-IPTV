import 'package:intl/intl.dart';

String timeText(DateTime time) => DateFormat('HH:mm').format(time.toLocal());

String timeRangeText(DateTime start, DateTime stop) =>
    '${timeText(start)} – ${timeText(stop)}';

/// Mitternacht des Tages in Gerätezeit, [offset] Tage weiter. Rechnet über den
/// Kalender, damit Tage mit Zeitumstellung stimmen.
DateTime dayOf(DateTime time, [int offset = 0]) {
  final local = time.toLocal();
  return DateTime(local.year, local.month, local.day + offset);
}

String dayText(DateTime day, {DateTime? now}) {
  final today = now ?? DateTime.now();
  final date = dayOf(day);
  if (date == dayOf(today)) return 'Heute';
  if (date == dayOf(today, 1)) return 'Morgen';
  if (date == dayOf(today, -1)) return 'Gestern';
  const weekdays = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
  return '${weekdays[date.weekday - 1]} ${DateFormat('dd.MM.').format(date)}';
}
