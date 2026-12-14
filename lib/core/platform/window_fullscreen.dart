import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

/// Vollbild des Programmfensters auf dem Desktop.
class WindowFullscreen {
  const WindowFullscreen();

  Future<bool> get isActive => windowManager.isFullScreen();

  Future<void> set(bool active) => windowManager.setFullScreen(active);
}

final windowFullscreenProvider = Provider((ref) => const WindowFullscreen());
