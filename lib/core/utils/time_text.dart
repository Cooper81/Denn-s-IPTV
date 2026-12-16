import 'package:intl/intl.dart';

import '../l10n/l10n.dart';

String timeText(DateTime time) =>
    DateFormat(appUse24h ? 'HH:mm' : 'h:mm a', 'en_US').format(time.toLocal());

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
  if (date == dayOf(today)) return tr('Heute');
  if (date == dayOf(today, 1)) return tr('Morgen');
  if (date == dayOf(today, -1)) return tr('Gestern');
  final weekdays = [
    tr('Mo'),
    tr('Di'),
    tr('Mi'),
    tr('Do'),
    tr('Fr'),
    tr('Sa'),
    tr('So'),
  ];
  return '${weekdays[date.weekday - 1]} ${DateFormat('dd.MM.').format(date)}';
}
