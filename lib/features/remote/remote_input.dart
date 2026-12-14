import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Tasten, die das Handy schicken darf, samt Entsprechung auf der Fernbedienung.
final _keys = <String, (LogicalKeyboardKey, PhysicalKeyboardKey)>{
  'up': (LogicalKeyboardKey.arrowUp, PhysicalKeyboardKey.arrowUp),
  'down': (LogicalKeyboardKey.arrowDown, PhysicalKeyboardKey.arrowDown),
  'left': (LogicalKeyboardKey.arrowLeft, PhysicalKeyboardKey.arrowLeft),
  'right': (LogicalKeyboardKey.arrowRight, PhysicalKeyboardKey.arrowRight),
  'ok': (LogicalKeyboardKey.enter, PhysicalKeyboardKey.enter),
  'back': (LogicalKeyboardKey.escape, PhysicalKeyboardKey.escape),
  'menu': (LogicalKeyboardKey.contextMenu, PhysicalKeyboardKey.contextMenu),
  'playPause': (
    LogicalKeyboardKey.mediaPlayPause,
    PhysicalKeyboardKey.mediaPlayPause,
  ),
  'rewind': (LogicalKeyboardKey.mediaRewind, PhysicalKeyboardKey.mediaRewind),
  'forward': (
    LogicalKeyboardKey.mediaFastForward,
    PhysicalKeyboardKey.mediaFastForward,
  ),
  'channelUp': (LogicalKeyboardKey.pageUp, PhysicalKeyboardKey.pageUp),
  'channelDown': (LogicalKeyboardKey.pageDown, PhysicalKeyboardKey.pageDown),
};

/// Löst eine Taste so aus, als käme sie von der Fernbedienung. Dadurch gilt
/// alles, was dort funktioniert, auch vom Handy: Fokus, Player, Dialoge.
/// Liefert `false` bei unbekannter Taste.
bool pressRemoteKey(String name) {
  final key = _keys[name];
  if (key == null) return false;
  final dispatch = ServicesBinding.instance.platformDispatcher.onKeyData;
  if (dispatch == null) return false;
  ui.KeyData data(ui.KeyEventType type) => ui.KeyData(
    timeStamp: Duration.zero,
    type: type,
    physical: key.$2.usbHidUsage,
    logical: key.$1.keyId,
    character: null,
    // Nur ein synthetisches Ereignis wird sofort zugestellt, die anderen warten
    // auf eine Meldung, die vom Handy nie kommt.
    synthesized: true,
  );
  dispatch(data(ui.KeyEventType.down));
  dispatch(data(ui.KeyEventType.up));
  return true;
}

/// Setzt den Text des gerade aktiven Eingabefelds. Auf dem Fernseher ist das
/// Feld nur angewählt, die Tastatur ist nicht offen, deshalb wird auch in den
/// Unterelementen des angewählten Elements gesucht.
bool setRemoteText(String text) {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return false;
  EditableTextState? state = context
      .findAncestorStateOfType<EditableTextState>();
  if (state == null) {
    void visit(Element element) {
      if (state != null) return;
      if (element is StatefulElement && element.state is EditableTextState) {
        state = element.state as EditableTextState;
        return;
      }
      element.visitChildren(visit);
    }

    (context as Element).visitChildren(visit);
  }
  final field = state;
  if (field == null) return false;
  field.userUpdateTextEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    ),
    SelectionChangedCause.keyboard,
  );
  return true;
}
