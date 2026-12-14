import '../database/app_database.dart';

/// Wie sich eine Sendung gerade ansehen lässt.
extension ProgramAccess on EpgProgram {
  bool isLiveAt(DateTime now) => !start.isAfter(now) && stop.isAfter(now);

  double progressAt(DateTime now) =>
      (now.difference(start).inSeconds / stop.difference(start).inSeconds)
          .clamp(0, 1)
          .toDouble();

  /// Vergangene und laufende Sendungen innerhalb der Archivtage des Senders.
  /// Die Kennzeichnung `has_archive` pflegen nicht alle Panels zuverlässig,
  /// deshalb entscheidet der Zeitraum.
  bool hasCatchUp(Channel channel, DateTime now) =>
      channel.archiveDays > 0 &&
      serverStart != null &&
      !start.isAfter(now) &&
      start.isAfter(now.subtract(Duration(days: channel.archiveDays)));
}
