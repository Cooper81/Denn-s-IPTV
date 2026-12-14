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

/// Maus, Tastatur und Fenster statt Touch oder Fernbedienung.
final isDesktopProvider = Provider<bool>((ref) => isDesktop);

bool get isDesktop =>
    Platform.isWindows || Platform.isMacOS || Platform.isLinux;
