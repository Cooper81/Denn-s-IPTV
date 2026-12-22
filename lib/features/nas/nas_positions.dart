// Merkt sich, wie weit eigene Videos vom NAS gesehen wurden. Sie stehen nicht in
// der Mediathek des Anbieters und damit auch nicht unter „Weitersehen“.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../data/repositories/settings_repository.dart';

/// Wie weit ein Video gesehen wurde.
class NasProgress {
  const NasProgress(this.position, this.duration, [this.updated = 0]);

  final Duration position;

  /// Länge, `Duration.zero`, wenn sie nicht bekannt ist.
  final Duration duration;

  /// Wann das vermerkt wurde, in Millisekunden. Beim Abgleich zwischen Geräten
  /// gilt der neuere Stand.
  final int updated;

  /// Kurz vor dem Ende gilt ein Video als gesehen.
  bool get watched => duration > Duration.zero && position >= duration * 0.95;

  /// 1 bis 99, `null` ohne bekannte Länge oder Stelle.
  int? get percent {
    if (duration <= Duration.zero || position <= Duration.zero) return null;
    return (position.inMilliseconds * 100 / duration.inMilliseconds)
        .round()
        .clamp(1, 99);
  }

  List<int> toJson() => [position.inSeconds, duration.inSeconds, updated];

  /// `[Sekunden, Länge, Zeitpunkt]`. Ältere Fassungen speicherten `[Sekunden,
  /// Länge]` oder nur die Sekunden.
  static NasProgress? fromJson(Object? json) {
    final list = switch (json) {
      final int seconds => [seconds, 0, 0],
      final List l when l.length >= 2 && l.every((n) => n is int) => [
        ...l.cast<int>(),
        if (l.length == 2) 0,
      ],
      _ => null,
    };
    return list == null
        ? null
        : NasProgress(
            Duration(seconds: list[0]),
            Duration(seconds: list[1]),
            list[2],
          );
  }
}

/// Die Stände eines Profils. Jedes Profil hat seine eigenen.
class NasPositions {
  NasPositions(this._settings, {this.profileId = 0});

  static const _legacyKey = 'nas.positions';
  static const _limit = 1000;

  /// Davor lohnt die Frage nicht.
  static const _minimum = Duration(seconds: 30);

  final SettingsRepository _settings;
  final int profileId;
  Future<void> _pending = Future.value();

  String get _key => 'nas.positions.$profileId';

  /// Wartet, bis alles Gemeldete gespeichert ist.
  Future<void> flush() => _pending;

  Future<Map<String, NasProgress>> _read() async {
    final stored = await _settings.readAll();
    // Bis ein Profil etwas vermerkt, gelten die Stände aus der Zeit, als sie
    // noch für alle zusammen gespeichert wurden.
    final text = stored[_key] ?? stored[_legacyKey];
    if (text == null) return {};
    try {
      final json = jsonDecode(text);
      return {
        if (json is Map)
          for (final e in json.entries)
            '${e.key}': ?NasProgress.fromJson(e.value),
      };
    } on FormatException {
      return {};
    }
  }

  Future<void> _write(Map<String, NasProgress> all) {
    while (all.length > _limit) {
      all.remove(all.keys.first);
    }
    return _settings.write(
      _key,
      jsonEncode({for (final e in all.entries) e.key: e.value.toJson()}),
    );
  }

  Future<Map<String, NasProgress>> all() async {
    await _pending;
    return _read();
  }

  /// Wo es weitergeht, bei einem gesehenen Video am Anfang.
  Future<Duration> of(String id) async {
    final progress = (await all())[id];
    if (progress == null || progress.watched) return Duration.zero;
    return progress.position;
  }

  /// Die Stände eines Servers mit dem Pfad als Schlüssel, nur unterhalb von
  /// [under].
  Future<Map<String, NasProgress>> forServer(
    int serverId, {
    required String under,
  }) async {
    final prefix = '$serverId:';
    final folder = under.endsWith('/') ? under : '$under/';
    return {
      for (final e in (await all()).entries)
        if (e.key.startsWith(prefix) &&
            e.key.substring(prefix.length).startsWith(folder))
          e.key.substring(prefix.length): e.value,
    };
  }

  /// Übernimmt Stände von einem anderen Gerät.
  Future<void> apply(int serverId, Map<String, NasProgress> incoming) {
    return _pending = _pending.then((_) async {
      final all = await _read();
      for (final e in incoming.entries) {
        all
          ..remove('$serverId:${e.key}')
          ..['$serverId:${e.key}'] = e.value;
      }
      await _write(all);
    });
  }

  /// Nimmt während der Wiedergabe von [id] die Stelle entgegen.
  void Function(Duration position, Duration duration) recorder(String id) {
    Duration? saved;
    return (position, duration) {
      if (duration <= Duration.zero || position < _minimum) return;
      final done = position >= duration * 0.95;
      final last = saved;
      if (!done &&
          last != null &&
          (position - last).abs() < const Duration(seconds: 5)) {
        return;
      }
      saved = position;
      final now = DateTime.now().millisecondsSinceEpoch;
      _pending = _pending.then((_) async {
        final all = await _read()
          ..remove(id);
        all[id] = NasProgress(position, duration, now);
        await _write(all);
      });
    };
  }
}

/// Der Stand aller Videos des aktiven Profils, neu gelesen mit
/// `ref.invalidate`.
final nasProgressProvider = FutureProvider<Map<String, NasProgress>>((
  ref,
) async {
  final profile = await ref.watch(activeProfileProvider.future);
  if (profile == null) return const {};
  return NasPositions(
    ref.watch(settingsRepositoryProvider),
    profileId: profile.id,
  ).all();
});
