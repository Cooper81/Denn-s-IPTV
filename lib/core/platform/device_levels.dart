import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:volume_controller/volume_controller.dart';

/// Helligkeit und Lautstärke des Smartphones, jeweils 0 bis 1.
class DeviceLevels {
  const DeviceLevels();

  Future<double> get brightness => ScreenBrightness.instance.application;

  /// Gilt nur innerhalb der App, bis [resetBrightness] sie freigibt.
  Future<void> setBrightness(double value) => _ignoreUnsupported(
    () => ScreenBrightness.instance.setApplicationScreenBrightness(value),
  );

  Future<void> resetBrightness() => _ignoreUnsupported(
    ScreenBrightness.instance.resetApplicationScreenBrightness,
  );

  /// Die Gerätelautstärke gibt es nur auf dem Smartphone. Unter Linux ist das
  /// Plugin gar nicht dabei, dort steuert der Player die Lautstärke selbst.
  static bool get _hasVolume => !Platform.isLinux;

  Future<double> get volume async =>
      _hasVolume ? VolumeController.instance.getVolume() : 1.0;

  Future<void> setVolume(double value) async {
    if (!_hasVolume) return;
    // Die App zeigt ihre eigene Anzeige.
    VolumeController.instance.showSystemUI = false;
    await _ignoreUnsupported(() => VolumeController.instance.setVolume(value));
  }

  static Future<void> _ignoreUnsupported(Future<void> Function() action) async {
    try {
      await action();
    } on PlatformException {
      // Einzelne Geräte erlauben das nicht. Die Wiedergabe läuft weiter.
    }
  }
}

final deviceLevelsProvider = Provider((ref) => const DeviceLevels());
