import '../../data/database/app_database.dart';

/// Abschnitt einer Zeile im TV-Guide. Ohne [program] eine Lücke im Programm.
class GuideSlot {
  const GuideSlot(this.start, this.stop, [this.program]);

  final DateTime start;
  final DateTime stop;
  final EpgProgram? program;

  bool contains(DateTime time) => !start.isAfter(time) && stop.isAfter(time);
}

/// Lückenlose, überschneidungsfreie Zeile von [from] bis [to]. Viele Anbieter
/// liefern Sendungen, die sich überlappen oder doppelt vorkommen.
List<GuideSlot> guideSlots(
  List<EpgProgram> programs,
  DateTime from,
  DateTime to,
) {
  final slots = <GuideSlot>[];
  var end = from;
  for (final program in programs) {
    final start = program.start.isBefore(end) ? end : program.start;
    final stop = program.stop.isAfter(to) ? to : program.stop;
    if (!stop.isAfter(start)) continue;
    if (start.isAfter(end)) slots.add(GuideSlot(end, start));
    slots.add(GuideSlot(start, stop, program));
    end = stop;
  }
  if (to.isAfter(end)) slots.add(GuideSlot(end, to));
  return slots;
}

/// Abgerundet auf die halbe Stunde.
DateTime floorToHalfHour(DateTime time) {
  final local = time.toLocal();
  return local.subtract(
    Duration(
      minutes: local.minute % 30,
      seconds: local.second,
      milliseconds: local.millisecond,
      microseconds: local.microsecond,
    ),
  );
}
