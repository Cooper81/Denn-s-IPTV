import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/window_manager.dart';

import 'app.dart';
import 'core/platform/device.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  // Macht den Text der LICENSE-Datei auch in der App verfügbar.
  LicenseRegistry.addLicense(() async* {
    final text = await rootBundle.loadString('LICENSE');
    yield LicenseEntryWithLineBreaks(const ['denns_iptv'], text);
  });

  if (isDesktop) {
    await windowManager.ensureInitialized();
    await windowManager.setMinimumSize(const Size(480, 480));
  }
  final isTv = await detectTv();
  if (isTv) {
    // Ohne Touchscreen muss der Fokusrahmen vom ersten Bild an sichtbar sein.
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    // Fire TV Sticks haben wenig Arbeitsspeicher, Standard wären 100 MB.
    PaintingBinding.instance.imageCache.maximumSizeBytes = 40 << 20;
  }

  runApp(
    ProviderScope(
      overrides: [isTvProvider.overrideWithValue(isTv)],
      // Fehler zeigt die Oberfläche an, wiederholt wird nur auf Wunsch.
      retry: (_, _) => null,
      child: const DennsIptvApp(),
    ),
  );
}
