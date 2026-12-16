// Merkt sich, wo eigene Videos vom NAS angehalten wurden. Sie stehen nicht in
// der Mediathek des Anbieters und damit auch nicht unter „Weitersehen“.
import 'dart:async';
import 'dart:convert';

import '../../data/repositories/settings_repository.dart';

class NasPositions {
  NasPositions(this._settings);

  static const _key = 'nas.positions';
  static const _limit = 200;

  /// Davor lohnt die Frage nicht.
  static const _minimum = Duration(seconds: 30);

  final SettingsRepository _settings;
  Future<void> _pending = Future.value();

  Future<Map<String, int>> _read() async {
    final text = (await _settings.readAll())[_key];
    if (text == null) return {};
    try {
      final json = jsonDecode(text);
      return {
        if (json is Map)
          for (final e in json.entries)
            if (e.value is int) '${e.key}': e.value as int,
      };
    } on FormatException {
      return {};
    }
  }

  Future<Duration> of(String id) async {
    await _pending;
    return Duration(seconds: (await _read())[id] ?? 0);
  }

  /// Nimmt während der Wiedergabe von [id] die Stelle entgegen. Kurz vor dem
  /// Ende gilt das Video als gesehen.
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
        if (!done) all[id] = position.inSeconds;
        while (all.length > _limit) {
          all.remove(all.keys.first);
        }
        await _settings.write(_key, all.isEmpty ? null : jsonEncode(all));
      });
    };
  }
}
