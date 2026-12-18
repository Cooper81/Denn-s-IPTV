import 'package:material_ui/material_ui.dart';

/// Sagt Texten darunter, ob ihr Eintrag gerade markiert ist oder der Zeiger
/// darauf steht.
class Highlight extends InheritedWidget {
  const Highlight({super.key, required this.active, required super.child});

  final bool active;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Highlight>()?.active ?? false;

  @override
  bool updateShouldNotify(Highlight old) => active != old.active;
}

/// Ohne Zeiger und Markierung, also am Handy: Zu lange Texte laufen immer.
class MarqueeAlways extends InheritedWidget {
  const MarqueeAlways({super.key, required this.always, required super.child});

  final bool always;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MarqueeAlways>()?.always ??
      false;

  @override
  bool updateShouldNotify(MarqueeAlways old) => always != old.always;
}

/// Für Kacheln, deren Titel unter der anwählbaren Fläche steht: Markiert ist
/// alles, sobald etwas darin angewählt ist oder der Zeiger darüber steht.
class HighlightScope extends StatefulWidget {
  const HighlightScope({super.key, required this.child});

  final Widget child;

  @override
  State<HighlightScope> createState() => _HighlightScopeState();
}

class _HighlightScopeState extends State<HighlightScope> {
  bool _focused = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    includeSemantics: false,
    onFocusChange: (value) => setState(() => _focused = value),
    child: MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Highlight(active: _focused || _hovered, child: widget.child),
    ),
  );
}
