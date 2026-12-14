import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Tastenbelegung der gesamten App.
///
/// Wie der Flutter-Standard, nur reagiert "OK" nicht auf Tastenwiederholung:
/// Sonst öffnet langes Drücken auf der Fernbedienung den nächsten Screen und
/// löst dort sofort wieder aus. Esc geht wie die Zurück-Taste einen Schritt
/// zurück.
final Map<ShortcutActivator, Intent> appShortcuts = {
  for (final MapEntry(:key, :value) in WidgetsApp.defaultShortcuts.entries)
    if (value is! ActivateIntent && value is! DismissIntent) key: value,
  for (final key in const [
    LogicalKeyboardKey.select,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.numpadEnter,
    LogicalKeyboardKey.space,
    LogicalKeyboardKey.gameButtonA,
  ])
    SingleActivator(key, includeRepeats: false): const ActivateIntent(),
  const SingleActivator(LogicalKeyboardKey.escape, includeRepeats: false):
      const BackIntent(),
};

class BackIntent extends Intent {
  const BackIntent();
}

class BackAction extends Action<BackIntent> {
  BackAction(this.navigatorKey);

  final GlobalKey<NavigatorState> navigatorKey;

  @override
  Object? invoke(BackIntent intent) => navigatorKey.currentState?.maybePop();
}
