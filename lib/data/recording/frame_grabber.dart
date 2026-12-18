import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

const _android = MethodChannel('denns/frame');

/// Holt ein Bild aus einem Video, als JPEG, `null`, wenn keines zu bekommen ist.
///
/// Android hat dafür eine eigene Funktion. Sonst läuft kurz ein zweiter,
/// stummer Player ohne Anzeige.
Future<Uint8List?> grabFrame(
  Uri video, {
  Duration at = const Duration(seconds: 8),
}) async {
  if (Platform.isAndroid) {
    try {
      return await _android
          .invokeMethod<Uint8List>('grab', {
            'video': video.isScheme('file') ? video.toFilePath() : '$video',
            'atMicros': at.inMicroseconds,
          })
          .timeout(const Duration(seconds: 40));
    } on Object {
      return null;
    }
  }
  Player? player;
  try {
    player = Player();
    // Ohne Ausgabe würde der Videoteil gar nicht dekodiert.
    VideoController(player);
    // Die Ausgabe richtet sich erst nach dem nächsten Bild der Oberfläche ein,
    // in Ruhe käme keines.
    WidgetsBinding.instance.scheduleFrame();
    return await _grab(player, video, at).timeout(const Duration(seconds: 40));
  } on Object {
    return null;
  } finally {
    // Nicht warten: Hängt der Player, soll das niemanden aufhalten.
    unawaited(player?.dispose());
  }
}

Future<Uint8List?> _grab(Player player, Uri video, Duration at) async {
  await player.setVolume(0);
  final size = player.stream.width.firstWhere((w) => (w ?? 0) > 0);
  await player.open(Media(video.toString()));
  await size.timeout(const Duration(seconds: 15));
  // Nicht gleich das erste Bild, das ist oft schwarz.
  final length = player.state.duration;
  final target = length > at * 2 || length == Duration.zero ? at : length ~/ 2;
  if (target > Duration.zero) await player.seek(target);
  await Future<void>.delayed(const Duration(seconds: 2));
  return player.screenshot();
}
