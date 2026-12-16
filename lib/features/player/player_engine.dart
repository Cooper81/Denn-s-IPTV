import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/platform/device.dart';
import 'media_kit_engine.dart';
import 'media_tracks.dart';
import 'player_settings.dart';

/// Die eigentliche Abspieltechnik. Getrennt, damit sich die Steuerung ohne
/// libmpv testen lässt.
abstract class PlayerEngine {
  final position = ValueNotifier(Duration.zero);

  /// Null, solange unbekannt und bei Live.
  final duration = ValueNotifier(Duration.zero);

  /// Bis hierhin ist der Titel vorgeladen.
  final buffered = ValueNotifier(Duration.zero);
  final buffering = ValueNotifier(false);
  final tracks = ValueNotifier(const MediaTracks());

  /// Das Ende ist erreicht oder die Verbindung abgebrochen, beides lässt sich
  /// hier nicht unterscheiden.
  VoidCallback? onCompleted;

  /// Der Stream ließ sich nicht öffnen.
  VoidCallback? onFailed;

  /// Beginnt sofort mit der Wiedergabe und setzt alle Werte zurück.
  Future<void> open(Uri uri, PlayerSettings settings, {Duration? startAt});

  /// Beendet die Verbindung zum Server.
  Future<void> stop();
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setSpeed(double speed);

  /// Verschiebt den Ton gegen das Bild, für den laufenden Titel. Positiv
  /// heißt: Der Ton kommt später.
  Duration get audioDelay => _audioDelay;
  Duration _audioDelay = Duration.zero;

  Future<void> setAudioDelay(Duration delay) async => _audioDelay = delay;
  Future<void> selectAudio(String id);
  Future<void> selectSubtitle(String? id);
  Future<void> setDecoder(VideoDecoder decoder);

  /// 0 bis 100.
  Future<void> setVolume(double volume);

  Widget buildVideo(BoxFit fit);

  @mustCallSuper
  Future<void> dispose() async {
    onCompleted = null;
    onFailed = null;
    position.dispose();
    duration.dispose();
    buffered.dispose();
    buffering.dispose();
    tracks.dispose();
  }
}

final playerEngineProvider =
    Provider<PlayerEngine Function(PlayerSettings settings)>((ref) {
      final isTv = ref.watch(isTvProvider);
      return (settings) => MediaKitEngine(settings, lowMemory: isTv);
    });
