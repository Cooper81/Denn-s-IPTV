import 'dart:async';
import 'dart:collection';

import 'package:drift/drift.dart';

import '../database/app_database.dart';
import '../xtream/xtream_client.dart';
import '../xtream/xtream_exception.dart';
import '../xtream/xtream_models.dart';

class NowNext {
  const NowNext({this.now, this.next});

  bool get isComplete => now != null && next != null;

  final EpgProgram? now;
  final EpgProgram? next;
}

/// Programmdaten je Sender, bei Bedarf geladen und lokal gespeichert.
class EpgRepository {
  EpgRepository(this._db, this._client, this.profileId);

  static const _shortMaxAge = Duration(minutes: 30);
  static const _fullMaxAge = Duration(hours: 4);

  /// Beim Scrollen durch Senderlisten fragen viele Zeilen gleichzeitig an.
  /// Manche Server sperren dafür das Konto, daher die Begrenzung.
  static const _maxParallelRequests = 3;

  final AppDatabase _db;
  final XtreamClient _client;
  final int profileId;

  /// Zeitpunkt der letzten Abfrage je Sender, auch wenn sie leer blieb. Sonst
  /// würden Sender ohne Programmdaten ständig neu abgefragt.
  final _shortFetched = <int, DateTime>{};
  final _fullFetched = <int, DateTime>{};
  final _pending = <(int, bool), Future<void>>{};
  final _waiting = Queue<Completer<void>>();
  int _active = 0;

  /// Laufende und nächste Sendung, nur aus dem Speicher.
  Future<NowNext> storedNowNext(Channel channel) =>
      _readNowNext(channel.streamId);

  /// Laufende und nächste Sendung. Ohne Verbindung zählt der gespeicherte Stand.
  Future<NowNext> nowNext(Channel channel) async {
    final stored = await _readNowNext(channel.streamId);
    if (stored.isComplete) return stored;
    if (channel.epgChannelId == null ||
        _isFresh(_shortFetched, channel.streamId, _shortMaxAge)) {
      return stored;
    }
    try {
      await _load(channel.streamId, full: false);
    } on XtreamException {
      return stored;
    }
    return _readNowNext(channel.streamId);
  }

  /// Alle Sendungen im Zeitraum, für Timeline und Catch-up.
  Future<List<EpgProgram>> programs(
    Channel channel, {
    required DateTime from,
    required DateTime to,
  }) async {
    if (channel.epgChannelId != null &&
        !_isFresh(_fullFetched, channel.streamId, _fullMaxAge)) {
      try {
        await _load(channel.streamId, full: true);
      } on XtreamException {
        final stored = await _read(channel.streamId, from, to);
        if (stored.isEmpty) rethrow;
        return stored;
      }
    }
    return _read(channel.streamId, from, to);
  }

  /// Entfernt Sendungen, die kein Server mehr im Archiv hat.
  Future<void> deleteOutdated() =>
      (_db.delete(_db.epgPrograms)..where(
            (p) => p.stop.isSmallerThanValue(
              DateTime.now().subtract(const Duration(days: 30)),
            ),
          ))
          .go();

  bool _isFresh(Map<int, DateTime> fetched, int streamId, Duration maxAge) {
    final time = fetched[streamId];
    return time != null && DateTime.now().difference(time).abs() < maxAge;
  }

  /// Gleichzeitige Anfragen für denselben Sender teilen sich einen Abruf.
  Future<void> _load(int streamId, {required bool full}) =>
      _pending[(streamId, full)] ??= _fetch(streamId, full: full).whenComplete(
        () {
          _pending.remove((streamId, full));
        },
      );

  Future<void> _fetch(int streamId, {required bool full}) async {
    final programs = await _limited(
      () => full ? _client.fullEpg(streamId) : _client.shortEpg(streamId),
    );
    await _store(streamId, programs);
    final now = DateTime.now();
    if (full) _fullFetched[streamId] = now;
    _shortFetched[streamId] = now;
  }

  Future<T> _limited<T>(Future<T> Function() request) async {
    if (_active >= _maxParallelRequests) {
      // Der Platz wird beim Freigeben direkt weitergereicht.
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    } else {
      _active++;
    }
    try {
      return await request();
    } finally {
      if (_waiting.isEmpty) {
        _active--;
      } else {
        _waiting.removeFirst().complete();
      }
    }
  }

  /// Ersetzt alles im gelieferten Zeitraum, damit nach Programmänderungen keine
  /// alten Sendungen dazwischen stehen bleiben.
  Future<void> _store(int streamId, List<XtreamProgram> programs) async {
    if (programs.isEmpty) return;
    var first = programs.first.start;
    var last = programs.first.stop;
    for (final program in programs) {
      if (program.start.isBefore(first)) first = program.start;
      if (program.stop.isAfter(last)) last = program.stop;
    }
    await _db.batch((batch) {
      batch
        ..deleteWhere(
          _db.epgPrograms,
          (p) =>
              p.profileId.equals(profileId) &
              p.streamId.equals(streamId) &
              p.stop.isBiggerThanValue(first) &
              p.start.isSmallerThanValue(last),
        )
        ..insertAllOnConflictUpdate(_db.epgPrograms, [
          for (final program in programs)
            EpgProgramsCompanion.insert(
              profileId: profileId,
              streamId: streamId,
              start: program.start,
              stop: program.stop,
              title: program.title,
              description: Value(program.description),
              hasArchive: program.hasArchive,
              serverStart: Value(program.serverStart),
            ),
        ]);
    });
  }

  Future<NowNext> _readNowNext(int streamId) async {
    final now = DateTime.now();
    final upcoming =
        await (_db.select(_db.epgPrograms)
              ..where(
                (p) =>
                    p.profileId.equals(profileId) &
                    p.streamId.equals(streamId) &
                    p.stop.isBiggerThanValue(now),
              )
              ..orderBy([(p) => OrderingTerm.asc(p.start)])
              ..limit(2))
            .get();
    if (upcoming.isEmpty) return const NowNext();
    if (upcoming.first.start.isAfter(now)) return NowNext(next: upcoming.first);
    return NowNext(now: upcoming.first, next: upcoming.elementAtOrNull(1));
  }

  Future<List<EpgProgram>> _read(int streamId, DateTime from, DateTime to) =>
      (_db.select(_db.epgPrograms)
            ..where(
              (p) =>
                  p.profileId.equals(profileId) &
                  p.streamId.equals(streamId) &
                  p.stop.isBiggerThanValue(from) &
                  p.start.isSmallerThanValue(to),
            )
            ..orderBy([(p) => OrderingTerm.asc(p.start)]))
          .get();
}
