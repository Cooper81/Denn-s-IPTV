import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../data/repositories/user_data_repository.dart';
import 'playback.dart';
import 'player_engine.dart';
import 'player_settings.dart';
import 'progress_tracker.dart';

enum PlaybackPhase {
  loading,
  playing,

  /// Die Verbindung brach ab und wird gerade neu aufgebaut.
  reconnecting,
  failed,
  ended,
}

/// Ablauf der Wiedergabe: umschalten, wiederverbinden, spulen, nächste Folge.
class PlaybackController extends ChangeNotifier {
  PlaybackController(
    this._engine,
    PlaybackRequest request, {
    required this._settings,
    required this.onSettingsChanged,
    this.userData,
    this._adopt = false,
  }) : _request = request {
    _engine
      ..onCompleted = _onCompleted
      ..onFailed = _onFailed;
    _engine.position.addListener(_onPosition);
    unawaited(_engine.setVolume(_settings.volume));
    _watchdog = Timer.periodic(const Duration(seconds: 1), (_) => _watch());
    _start(request);
  }

  /// Wartezeit, bevor die nächste Folge von selbst beginnt.
  static const nextDelay = 8;

  /// Beim schnellen Zappen wird nur der letzte Sender wirklich geöffnet.
  static const zapDelay = Duration(milliseconds: 350);

  /// Gehaltene Pfeiltaste: erst am Ende wird einmal gespult.
  static const _seekDelay = Duration(milliseconds: 350);

  /// So lange darf das Bild stehen, bevor neu verbunden wird.
  static const _stallLimit = 20;

  final PlayerEngine _engine;
  final UserDataRepository? userData;

  /// Der Stream läuft schon und wird beim ersten Mal nicht neu geöffnet.
  bool _adopt;
  final ValueChanged<PlayerSettings> onSettingsChanged;

  /// Angezeigte Position, beim Spulen schon das Ziel.
  final position = ValueNotifier(Duration.zero);

  PlayerSettings _settings;
  PlaybackRequest _request;
  PlaybackRequest? _next;
  PlaybackPhase _phase = PlaybackPhase.loading;
  ProgressTracker? _tracker;
  bool _paused = false;
  double _speed = 1;
  bool _suspended = false;
  bool _disposed = false;
  int _nextIn = nextDelay;

  /// Meldungen des vorigen Streams werden bis zum Öffnen ignoriert.
  bool _accepting = false;
  int _openToken = 0;

  /// Letzter bekannter Stand. Die Technik setzt ihre Werte am Ende zurück.
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  /// Position, an der die aktuelle Verbindung begann.
  Duration? _connectedAt;
  bool _hasPlayed = false;
  int _attempts = 0;
  int _stalledSeconds = 0;

  Duration? _seekTarget;
  late final Timer _watchdog;
  Timer? _openTimer;
  Timer? _seekTimer;
  Timer? _seekHoldTimer;
  Timer? _nextTimer;

  PlaybackRequest get request => _request;
  PlaybackRequest? get next => _next;
  PlaybackPhase get phase => _phase;
  PlayerSettings get settings => _settings;

  /// Wiedergabetempo, gilt nur für den laufenden Titel.
  double get speed => _speed;

  /// Vom Nutzer angehalten.
  bool get isPaused => _paused;

  /// Sekunden bis zur nächsten Folge.
  int get nextIn => _nextIn;
  bool get canZap => _request.zap?.call(1) != null;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _start(PlaybackRequest request, {Duration delay = Duration.zero}) {
    request.onStart?.call();
    unawaited(_tracker?.save());
    _request = request;
    _next = request.next?.call();
    final data = userData;
    final item = request.watched;
    _tracker = data == null || item == null
        ? null
        : ProgressTracker(data, item, upNext: _next?.watched);
    _hasPlayed = false;
    _attempts = 0;
    _duration = Duration.zero;
    _connect(request.startAt, delay: delay);
  }

  /// Öffnet den aktuellen Titel ab [from].
  void _connect(
    Duration from, {
    Duration delay = Duration.zero,
    PlaybackPhase phase = PlaybackPhase.loading,
  }) {
    _cancelTimers();
    _accepting = false;
    _seekTarget = null;
    _paused = false;
    _speed = 1;
    _connectedAt = null;
    _stalledSeconds = 0;
    _position = from;
    position.value = from;
    _phase = phase;
    final token = ++_openToken;
    if (delay == Duration.zero) {
      unawaited(_open(token, from));
    } else {
      _openTimer = Timer(delay, () => unawaited(_open(token, from)));
    }
    _notify();
  }

  Future<void> _open(int token, Duration from) async {
    if (_adopt) {
      _adopt = false;
      if (token == _openToken && !_disposed) _accepting = true;
      return;
    }
    await _engine.open(
      _request.uri,
      _settings,
      startAt: _request.isLive ? null : from,
    );
    if (token == _openToken && !_disposed) _accepting = true;
  }

  void _cancelTimers() {
    _openTimer?.cancel();
    _seekTimer?.cancel();
    _seekHoldTimer?.cancel();
    _nextTimer?.cancel();
  }

  void _onPosition() {
    final current = _engine.position.value;
    if (!_accepting || current <= Duration.zero) return;
    if (_phase == PlaybackPhase.ended || _phase == PlaybackPhase.failed) return;
    _stalledSeconds = 0;
    _hasPlayed = true;
    final connectedAt = _connectedAt ??= current;
    // Erst eine stabile Verbindung zählt als Erfolg, sonst würde ein Stream,
    // der immer wieder abreißt, endlos neu geöffnet.
    if ((current - connectedAt).abs() > const Duration(seconds: 10)) {
      _attempts = 0;
    }
    if (_engine.duration.value > Duration.zero) {
      _duration = _engine.duration.value;
    }
    if (_phase != PlaybackPhase.playing) {
      _phase = PlaybackPhase.playing;
      _notify();
    }
    final target = _seekTarget;
    if (target != null) {
      // Kurz nach dem Spulen kommen noch Meldungen von der alten Stelle.
      final arrived =
          (current - target).abs() < const Duration(seconds: 3) &&
          !(_seekTimer?.isActive ?? false);
      if (!arrived) return;
      _seekTarget = null;
    }
    _position = current;
    position.value = current;
    _tracker?.update(_position, _duration);
    _request.onProgress?.call(_position, _duration);
  }

  void _watch() {
    if (!_accepting || _paused || _suspended) return;
    if (_phase == PlaybackPhase.ended || _phase == PlaybackPhase.failed) return;
    if (++_stalledSeconds >= _stallLimit) _onConnectionLost();
  }

  void _onFailed() {
    if (_accepting) _onConnectionLost();
  }

  void _onCompleted() {
    if (!_accepting) return;
    // Bricht die Verbindung ab, meldet libmpv das genauso wie das echte Ende.
    final aborted = _duration > Duration.zero && _position < _duration * 0.9;
    if (_request.isLive || !_hasPlayed || aborted) {
      _onConnectionLost();
      return;
    }
    _cancelTimers();
    _accepting = false;
    unawaited(_tracker?.finish());
    _request.onProgress?.call(_duration, _duration);
    _phase = PlaybackPhase.ended;
    _nextIn = nextDelay;
    if (_next != null && _settings.autoNext) {
      _nextTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (_nextIn > 1) {
          _nextIn--;
          _notify();
        } else {
          playNext();
        }
      });
    }
    _notify();
  }

  /// Versucht es mit wachsendem Abstand erneut. Ein Stream, der noch nie lief,
  /// ist meist gar nicht verfügbar, dort genügen wenige Versuche.
  void _onConnectionLost() {
    if (_attempts >= (_hasPlayed ? 5 : 2)) {
      _cancelTimers();
      _accepting = false;
      _phase = PlaybackPhase.failed;
      unawaited(_engine.stop());
      _notify();
      return;
    }
    final delay = Duration(seconds: math.min(1 << _attempts, 8));
    _attempts++;
    _connect(
      _seekTarget ?? _position,
      delay: delay,
      phase: PlaybackPhase.reconnecting,
    );
  }

  void retry() {
    _attempts = 0;
    _connect(_position);
  }

  void restart() => _start(_request.restarted());

  void playNext() {
    final next = _next;
    if (next != null) _start(next);
  }

  /// Schaltet um [step] Plätze weiter. Liefert `false` ohne Senderliste.
  bool zap(int step) {
    final request = _request.zap?.call(step);
    if (request == null) return false;
    _start(request, delay: zapDelay);
    return true;
  }

  void togglePause() {
    if (_phase != PlaybackPhase.playing) return;
    if (!_paused) {
      _paused = true;
      unawaited(_engine.pause());
      unawaited(_tracker?.save());
    } else if (_request.isLive) {
      // Live geht es in der Gegenwart weiter, nicht an der alten Stelle.
      _connect(Duration.zero);
      return;
    } else {
      _paused = false;
      _stalledSeconds = 0;
      unawaited(_engine.play());
    }
    _notify();
  }

  void seekBy(Duration step) => seekTo((_seekTarget ?? _position) + step);

  void seekTo(Duration target) {
    if (_request.isLive || _phase != PlaybackPhase.playing) return;
    // Nicht ganz ans Ende, sonst beginnt versehentlich die nächste Folge.
    final last = _duration - const Duration(seconds: 5);
    if (_duration > Duration.zero && target > last) target = last;
    if (target < Duration.zero) target = Duration.zero;
    _seekTarget = target;
    position.value = target;
    _stalledSeconds = 0;
    _seekTimer?.cancel();
    _seekHoldTimer?.cancel();
    _seekTimer = Timer(_seekDelay, () {
      _position = target;
      unawaited(_engine.seek(target));
      _tracker?.update(target, _duration);
      // Springt der Server woanders hin, gilt danach die wirkliche Stelle.
      _seekHoldTimer = Timer(const Duration(seconds: 4), () {
        _seekTarget = null;
      });
    });
  }

  void _change(PlayerSettings settings) {
    _settings = settings;
    onSettingsChanged(settings);
    _notify();
  }

  /// Springt im Film um die eingestellte Länge vor, etwa über den Vorspann.
  void skipIntro() => seekBy(Duration(seconds: _settings.introSkipSeconds));

  void setSpeed(double speed) {
    _speed = speed;
    unawaited(_engine.setSpeed(speed));
    _notify();
  }

  void setFormat(PictureFormat format) =>
      _change(_settings.copyWith(format: format));

  void setDecoder(VideoDecoder decoder) {
    unawaited(_engine.setDecoder(decoder));
    _change(_settings.copyWith(decoder: decoder));
  }

  void setVolume(double volume) {
    final value = volume.clamp(0, 100).toDouble();
    unawaited(_engine.setVolume(value));
    _change(_settings.copyWith(volume: value));
  }

  /// Die Sprache gilt auch für die nächsten Titel.
  void selectAudio(String id) {
    unawaited(_engine.selectAudio(id));
    final language = _engine.tracks.value.audio
        .where((track) => track.id == id)
        .firstOrNull
        ?.language;
    if (language != null) _change(_settings.copyWith(audioLanguage: language));
  }

  void selectSubtitle(String? id) {
    unawaited(_engine.selectSubtitle(id));
    final language = _engine.tracks.value.subtitles
        .where((track) => track.id == id)
        .firstOrNull
        ?.language;
    if (id == null || language != null) {
      _change(_settings.copyWith(subtitleLanguage: () => language));
    }
  }

  /// Die App ist nicht mehr zu sehen. Live wird getrennt, denn die meisten
  /// Anbieter erlauben nur wenige gleichzeitige Verbindungen.
  void suspend() {
    if (_suspended) return;
    _suspended = true;
    unawaited(_tracker?.save());
    _nextTimer?.cancel();
    switch (_phase) {
      case PlaybackPhase.failed || PlaybackPhase.ended:
        return;
      case PlaybackPhase.playing when !_request.isLive:
        _paused = true;
        unawaited(_engine.pause());
        _notify();
      case _:
        _cancelTimers();
        _openToken++;
        _accepting = false;
        _phase = PlaybackPhase.loading;
        unawaited(_engine.stop());
    }
  }

  void resume() {
    if (!_suspended) return;
    _suspended = false;
    if (_phase == PlaybackPhase.loading) _connect(_position);
  }

  @override
  void dispose() {
    _disposed = true;
    _openToken++;
    _watchdog.cancel();
    _cancelTimers();
    unawaited(_tracker?.save());
    _engine.position.removeListener(_onPosition);
    position.dispose();
    super.dispose();
  }
}
