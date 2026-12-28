import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../data/xtream/xtream_client.dart';
import 'media_tracks.dart';
import 'player_engine.dart';
import 'player_settings.dart';

/// Wiedergabe mit libmpv.
class MediaKitEngine extends PlayerEngine {
  MediaKitEngine(PlayerSettings settings, {required bool lowMemory})
    : _player = Player(
        configuration: PlayerConfiguration(
          bufferSize: (lowMemory ? 20 : 48) << 20,
        ),
      ) {
    _controller = VideoController(
      _player,
      configuration: VideoControllerConfiguration(
        hwdec: _hwdec(settings.decoder),
      ),
    );
    _subscriptions.addAll([
      _player.stream.position.listen((value) => position.value = value),
      _player.stream.duration.listen((value) => duration.value = value),
      _player.stream.buffer.listen((value) => buffered.value = value),
      _player.stream.buffering.listen((value) => buffering.value = value),
      _player.stream.tracks.listen((_) => _tracksSoon()),
      // Die gewählte Spur ändert sich auch von selbst, etwa nach dem Start.
      _player.stream.track.listen((_) => _tracksSoon()),
      _player.stream.completed.listen((completed) {
        if (completed) onCompleted?.call();
      }),
      _player.stream.error.listen((_) => unawaited(_checkFailure())),
    ]);
    unawaited(_configure(lowMemory));
  }

  /// "a=129:de,128:en" in der Adresse des Proxys.
  static Map<int, String> _streamLanguagesOf(Uri uri) {
    final text = uri.host == '127.0.0.1' ? uri.queryParameters['a'] : null;
    return {
      for (final part in (text ?? '').split(','))
        if (part.split(':') case [final id, final language])
          ?int.tryParse(id): language,
    };
  }

  /// libmpv meldet, wenn der Player Spuren gefunden hat. Als Benachrichtigung
  /// statt als Abfrage, damit die Oberfläche nicht wartet.
  Future<void> _observeTrackList(bool observe) async {
    if (observe == _observing) return;
    _observing = observe;
    try {
      if (observe) {
        await _native.observeProperty('track-list', _onTrackList);
      } else {
        await _native.unobserveProperty('track-list');
      }
    } on Object {
      // Ohne die Meldung bleibt es bei der Wahl des Players.
    }
  }

  Future<void> _onTrackList(String json) async {
    if (_disposed || _streamLanguages.isEmpty) return;
    try {
      final list = jsonDecode(json);
      if (list is! List) return;
      String? audio;
      String? subtitle;
      for (final track in list) {
        if (track is! Map) continue;
        if (track['selected'] == true) {
          if (track['type'] == 'audio') audio = '${track['id']}';
          if (track['type'] == 'sub') subtitle = '${track['id']}';
        }
        if (track['type'] != 'audio') continue;
        final language = _streamLanguages[track['src-id']];
        final id = track['id'];
        if (language != null && id != null) _trackLanguages['$id'] = language;
      }
      _audioId = audio;
      _subtitleId = subtitle;
    } on Object {
      return;
    }
    _tracksSoon();
    final wanted = _wantedLanguage;
    if (wanted == null) return;
    final codes = languageCodes(wanted);
    final match = _trackLanguages.entries
        .where((e) => codes.contains(e.value))
        .firstOrNull;
    if (match == null) return;
    // Nur einmal: Danach gilt, was der Nutzer wählt.
    _wantedLanguage = null;
    // Nicht hier abwarten: Die Antwort auf den Befehl kommt über denselben
    // Kanal wie diese Meldung, der Kanal stünde sonst still.
    unawaited(Future(() => selectAudio(match.key)));
  }

  /// Untertitel dieser Formate sind Bilder. Sie zeichnet libmpv selbst ins
  /// Video, Text dagegen die Oberfläche.
  static const _bitmapCodecs = {
    'dvb_subtitle',
    'hdmv_pgs_subtitle',
    'dvd_subtitle',
    'xsub',
  };

  final Player _player;
  late final VideoController _controller;
  final _subscriptions = <StreamSubscription<void>>[];

  /// Sprache je Stream-Nummer, wenn der Stream sie nicht selbst nennt (DVD-ISO).
  Map<int, String> _streamLanguages = const {};

  /// Sprache je Spurnummer von libmpv, aus [_streamLanguages] abgeleitet.
  final _trackLanguages = <String, String>{};

  /// Ob noch die Spur in der gewünschten Sprache zu wählen ist.
  String? _wantedLanguage;

  /// Die gewählten Spuren. `_player.state.track` kennt nur, was über die
  /// Funktionen des Players gewählt wurde, nicht unsere Befehle an libmpv.
  String? _audioId;
  String? _subtitleId;

  /// Ob die Meldung über die Spurliste angemeldet ist. Nur für Abbilder mit
  /// Sprachangaben: Jede Meldung fragt libmpv, das hielte sonst bei Sendern
  /// die Oberfläche an.
  bool _observing = false;
  bool _disposed = false;
  Future<void> _lastChange = Future.value();

  /// Zählt die geöffneten Streams, damit späte Meldungen nicht dem falschen
  /// zugeordnet werden.
  int _opened = 0;

  /// Ein defekter Sender meldet Fehler und Spurwechsel in rascher Folge. Jede
  /// Nachfrage bei libmpv hält die Oberfläche an, deshalb wird gebündelt.
  bool _checkingFailure = false;
  Timer? _tracksTimer;

  void _tracksSoon() {
    if (_disposed || (_tracksTimer?.isActive ?? false)) return;
    _tracksTimer = Timer(
      const Duration(milliseconds: 400),
      () => unawaited(_readTracks()),
    );
  }

  NativePlayer get _native => _player.platform! as NativePlayer;

  static String _hwdec(VideoDecoder decoder) => switch (decoder) {
    VideoDecoder.software => 'no',
    VideoDecoder.hardware => Platform.isAndroid ? 'auto-safe' : 'auto',
  };

  Future<void> _configure(bool lowMemory) async {
    // Schont den Flash-Speicher, der Puffer im Arbeitsspeicher genügt.
    await _set('cache-on-disk', 'no');
    await _set('demuxer-max-back-bytes', '${(lowMemory ? 6 : 24) << 20}');
    // Standard sind 5 Sekunden, manche Server antworten langsamer.
    await _set('network-timeout', '15');
    // AVI-Dateien enthalten meist MPEG-4 (DivX, Xvid). Die Hardware-Decoder
    // vieler Android-Geräte lassen dabei das Bild stehen oder ruckeln, in der
    // Software läuft es bei dieser Auflösung problemlos.
    if (Platform.isAndroid) {
      await _set('hwdec-codecs', 'h264,hevc,mpeg2video,vp8,vp9,av1');
    }
  }

  /// Als Befehl statt als direkter Aufruf: `setProperty` wartet im Dart-Thread,
  /// bis libmpv antwortet, und hält so die ganze Oberfläche an, wenn libmpv
  /// gerade einen Stream öffnet. Auf dem Fire TV Stick beendet Android die App
  /// dann nach fünf Sekunden. Der Befehl läuft im Hintergrund.
  Future<void> _set(String property, String value) async {
    if (!_disposed) {
      await (_lastChange = _native.command(['set', property, value]));
    }
  }

  @override
  Future<void> open(
    Uri uri,
    PlayerSettings settings, {
    Duration? startAt,
  }) async {
    final opened = ++_opened;
    _streamLanguages = _streamLanguagesOf(uri);
    _trackLanguages.clear();
    _audioId = null;
    _subtitleId = null;
    unawaited(_observeTrackList(_streamLanguages.isNotEmpty));
    _wantedLanguage = _streamLanguages.isEmpty ? null : settings.audioLanguage;
    position.value = Duration.zero;
    duration.value = Duration.zero;
    buffered.value = Duration.zero;
    tracks.value = const MediaTracks();
    unawaited(_player.setRate(1));
    await setAudioDelay(Duration.zero);
    // Vom NAS darf der Decoder Bilder auslassen, damit das Bild dem Ton folgt,
    // statt immer weiter zurückzufallen.
    await _set('framedrop', uri.host == '127.0.0.1' ? 'decoder+vo' : 'vo');
    // Eine feste Spurnummer gälte sonst auch für den nächsten Titel.
    await _set('aid', 'auto');
    await _set('alang', languageCodes(settings.audioLanguage).join(','));
    final subtitles = settings.subtitleLanguage;
    await _set('sid', subtitles == null ? 'no' : 'auto');
    await _set(
      'slang',
      subtitles == null ? '' : languageCodes(subtitles).join(','),
    );
    if (_disposed || opened != _opened) return;
    await _player.open(
      Media(
        uri.toString(),
        start: startAt == null || startAt <= Duration.zero ? null : startAt,
        httpHeaders: const {'User-Agent': XtreamClient.userAgent},
      ),
    );
  }

  /// libmpv meldet auch harmlose Fehler, die Wiedergabe läuft dann weiter. Nur
  /// wenn nichts mehr geladen ist, war der Fehler endgültig.
  Future<void> _checkFailure() async {
    if (_checkingFailure) return;
    _checkingFailure = true;
    try {
      final opened = _opened;
      await Future<void>.delayed(const Duration(seconds: 1));
      if (_disposed || opened != _opened) return;
      final idle = await _native.getProperty('idle-active');
      if (_disposed || opened != _opened) return;
      if (idle == 'yes') onFailed?.call();
    } finally {
      _checkingFailure = false;
    }
  }

  Future<void> _readTracks() async {
    final opened = _opened;
    final available = _player.state.tracks;
    // Aus dem Stand des Players: Eine Abfrage bei libmpv würde warten.
    final audioId = _audioId ?? _player.state.track.audio.id;
    final subtitleId = _subtitleId ?? _player.state.track.subtitle.id;
    if (_disposed || opened != _opened) return;
    bool isReal(String id) => id != 'auto' && id != 'no';
    tracks.value = MediaTracks(
      audio: [
        for (final track in available.audio)
          if (isReal(track.id))
            MediaTrack(
              track.id,
              title: track.title,
              language: track.language ?? _trackLanguages[track.id],
              channels: track.channelscount,
            ),
      ],
      subtitles: [
        for (final track in available.subtitle)
          if (isReal(track.id))
            MediaTrack(track.id, title: track.title, language: track.language),
      ],
      audioId: isReal(audioId) ? audioId : null,
      subtitleId: isReal(subtitleId) ? subtitleId : null,
    );
    await _updateSubtitleRendering(tracks.value.subtitleId);
  }

  Future<void> _updateSubtitleRendering(String? id) {
    final isBitmap = _player.state.tracks.subtitle.any(
      (track) => track.id == id && _bitmapCodecs.contains(track.codec),
    );
    return _set('sub-visibility', isBitmap ? 'yes' : 'no');
  }

  @override
  Future<void> selectAudio(String id) async {
    _audioId = id;
    await _set('aid', id);
    if (!_disposed) await _readTracks();
  }

  @override
  Future<void> selectSubtitle(String? id) async {
    _subtitleId = id ?? 'no';
    await _set('sid', id ?? 'no');
    if (!_disposed) await _readTracks();
  }

  @override
  Future<void> setDecoder(VideoDecoder decoder) =>
      _set('hwdec', _hwdec(decoder));

  @override
  Future<void> setVolume(double volume) => _player.setVolume(volume);

  @override
  Future<void> stop() {
    _opened++;
    return _player.stop();
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setSpeed(double speed) => _player.setRate(speed);

  @override
  Future<void> setAudioDelay(Duration delay) async {
    await super.setAudioDelay(delay);
    await _set('audio-delay', '${delay.inMilliseconds / 1000}');
  }

  @override
  Widget buildVideo(BoxFit fit) => Video(
    controller: _controller,
    controls: NoVideoControls,
    fit: fit,
    // Der Wechsel in den Hintergrund wird im Player selbst behandelt.
    pauseUponEnteringBackgroundMode: false,
  );

  @override
  Future<void> dispose() async {
    _disposed = true;
    _tracksTimer?.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    await super.dispose();
    // Eine laufende Änderung darf libmpv nicht unter den Füßen wegfallen.
    await _lastChange;
    await _player.dispose();
  }
}
