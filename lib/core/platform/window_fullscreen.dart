import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

/// Vollbild des Programmfensters auf dem Desktop.
class WindowFullscreen {
  WindowFullscreen();

  /// Ob das Fenster vor dem Vollbild maximiert war.
  bool _wasMaximized = false;

  Future<bool> get isActive => windowManager.isFullScreen();

  Future<void> set(bool active) async {
    if (active) {
      if (await windowManager.isFullScreen()) return;
      // Ein maximiertes Fenster behält unter Windows sonst Titelleiste und
      // Rand, das Bild füllt dann den Bildschirm nicht ganz. Darum erst
      // normal machen und danach erst ins Vollbild.
      _wasMaximized = await windowManager.isMaximized();
      if (_wasMaximized) await windowManager.unmaximize();
      await windowManager.setFullScreen(true);
    } else {
      await windowManager.setFullScreen(false);
      if (_wasMaximized) {
        _wasMaximized = false;
        await windowManager.maximize();
      }
    }
  }
}

final windowFullscreenProvider = Provider((ref) => WindowFullscreen());
