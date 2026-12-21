// Merkt sich, wie weit eigene Videos vom NAS gesehen wurden. Sie stehen nicht in
// der Mediathek des Anbieters und damit auch nicht unter „Weitersehen“.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../data/repositories/settings_repository.dart';

/// Wie weit ein Video gesehen wurde.
class NasProgress {
  const NasProgress(this.position, this.duration);

  final Duration position;

  /// Länge, `Duration.zero`, wenn sie nicht bekannt ist.
  final Duration duration;

  /// Kurz vor dem Ende gilt ein Video als gesehen.
  bool get watched => duration > Duration.zero && position >= duration * 0.95;

  /// 1 bis 99, `null` ohne bekannte Länge oder Stelle.
  int? get percent {
    if (duration <= Duration.zero || position <= Duration.zero) return null;
    return (position.inMilliseconds * 100 / duration.inMilliseconds)
        .round()
        .clamp(1, 99);
  }
}

class NasPositions {
  NasPositions(this._settings);

  static const _key = 'nas.positions';
  static const _limit = 1000;

  /// Davor lohnt die Frage nicht.
  static const _minimum = Duration(seconds: 30);

  final SettingsRepository _settings;
  Future<void> _pending = Future.value();

  /// Wartet, bis alles Gemeldete gespeichert ist.
  Future<void> flush() => _pending;

  /// Je Video `[Sekunden, Länge in Sekunden]`. Ältere Fassungen speicherten nur
  /// die Sekunden und löschten gesehene Videos.
  Future<Map<String, List<int>>> _read() async {
    final text = (await _settings.readAll())[_key];
    if (text == null) return {};
    try {
      final json = jsonDecode(text);
      return {
        if (json is Map)
          for (final e in json.entries)
            if (e.value is int)
              '${e.key}': [e.value as int, 0]
            else if (e.value is List &&
                (e.value as List).length == 2 &&
                (e.value as List).every((n) => n is int))
              '${e.key}': (e.value as List).cast<int>(),
      };
    } on FormatException {
      return {};
    }
  }

  Future<Map<String, NasProgress>> all() async {
    await _pending;
    return {
      for (final e in (await _read()).entries)
        e.key: NasProgress(
          Duration(seconds: e.value[0]),
          Duration(seconds: e.value[1]),
        ),
    };
  }

  /// Wo es weitergeht, bei einem gesehenen Video am Anfang.
  Future<Duration> of(String id) async {
    final progress = (await all())[id];
    if (progress == null || progress.watched) return Duration.zero;
    return progress.position;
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
      _pending = _pending.then((_) async {
        final all = await _read()
          ..remove(id);
        all[id] = [position.inSeconds, duration.inSeconds];
        while (all.length > _limit) {
          all.remove(all.keys.first);
        }
        await _settings.write(_key, jsonEncode(all));
      });
    };
  }
}

/// Der Stand aller Videos, neu gelesen mit `ref.invalidate`.
final nasProgressProvider = FutureProvider<Map<String, NasProgress>>(
  (ref) => NasPositions(ref.watch(settingsRepositoryProvider)).all(),
);
