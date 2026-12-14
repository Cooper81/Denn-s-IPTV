import 'dart:async';

import '../../data/repositories/user_data_repository.dart';

/// Schreibt die Abspielposition während der Wiedergabe mit.
class ProgressTracker {
  ProgressTracker(this._userData, this._item, {this._upNext});

  /// Geht die App unerwartet aus, fehlt höchstens so viel.
  static const _interval = Duration(seconds: 10);

  final UserDataRepository _userData;
  final WatchedItem _item;
  final WatchedItem? _upNext;

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Duration? _savedPosition;
  Future<void> _pending = Future.value();

  void update(Duration position, Duration duration) {
    _position = position;
    if (duration > Duration.zero) _duration = duration;
    final saved = _savedPosition;
    if (saved == null || (position - saved).abs() >= _interval) {
      unawaited(save());
    }
  }

  /// Das Ende ist erreicht.
  Future<void> finish() {
    _position = _duration;
    return save();
  }

  /// Speichert sofort. Nacheinander, damit kein alter Stand einen neueren
  /// überschreibt.
  Future<void> save() {
    _savedPosition = _position;
    final position = _position;
    final duration = _duration;
    return _pending = _pending.then((_) async {
      final completed = await _userData.saveProgress(
        _item,
        position: position,
        duration: duration,
      );
      final upNext = _upNext;
      if (completed && upNext != null) await _userData.markUpNext(upNext);
    });
  }
}
