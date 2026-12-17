import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Ob die App auf einem Fernseher läuft. Wird in `main` einmalig gesetzt.
final isTvProvider = Provider<bool>((ref) => false);

Future<bool> detectTv() async {
  if (!Platform.isAndroid) return false;
  final info = await DeviceInfoPlugin().androidInfo;
  return info.systemFeatures.any(
    const {'android.software.leanback', 'amazon.hardware.fire_tv'}.contains,
  );
}

/// Kiosk-Modus unter Linux, etwa auf einem Raspberry Pi mit Touchdisplay: Der
/// Linux-Runner öffnet das Fenster mit DENNS_KIOSK=1 im Vollbild ohne
/// Titelleiste. Dann darf die App das Vollbild nicht verlassen.
final kioskProvider = Provider<bool>(
  (ref) => Platform.isLinux && Platform.environment['DENNS_KIOSK'] == '1',
);

/// Maus, Tastatur und Fenster statt Touch oder Fernbedienung.
final isDesktopProvider = Provider<bool>((ref) => isDesktop);

bool get isDesktop =>
    Platform.isWindows || Platform.isMacOS || Platform.isLinux;
