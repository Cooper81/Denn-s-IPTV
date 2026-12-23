import 'package:material_ui/material_ui.dart';

/// Kennzeichnet das Element, bei dem der Fokus eine [FocusColumn] zum ersten Mal
/// betritt, zum Beispiel die gewählte Kategorie.
class ColumnEntry extends InheritedWidget {
  const ColumnEntry({super.key, required this.isEntry, required super.child});

  final bool isEntry;

  @override
  bool updateShouldNotify(ColumnEntry oldWidget) => false;
}

/// Verbindet nebeneinanderliegende [FocusColumn]s.
class FocusColumnController {
  final _group = FocusNode(
    debugLabel: 'FocusColumn',
    skipTraversal: true,
    canRequestFocus: false,
  );
  FocusNode? _last;

  bool get hasFocus => _group.hasFocus;

  Iterable<FocusNode> get _targets => _group.descendants.where(
    (node) =>
        node.canRequestFocus && !node.skipTraversal && node.context != null,
  );

  /// Springt zum zuletzt gewählten Element, sonst zum [ColumnEntry] und sonst
  /// zum obersten. Liefert `false`, wenn die Spalte nichts Anwählbares enthält.
  bool enter({bool toFirst = false}) {
    final targets = _targets.toList();
    if (targets.isEmpty) return false;
    final last = _last;
    if (!toFirst && last != null && targets.contains(last)) {
      last.requestFocus();
      return true;
    }
    if (!toFirst) {
      for (final node in targets) {
        final entry = node.context!
            .getInheritedWidgetOfExactType<ColumnEntry>();
        if (entry != null && entry.isEntry) {
          node.requestFocus();
          return true;
        }
      }
    }
    targets.sort((a, b) {
      final vertical = a.rect.top.compareTo(b.rect.top);
      return vertical != 0 ? vertical : a.rect.left.compareTo(b.rect.left);
    });
    targets.first.requestFocus();
    return true;
  }

  /// Setzt den Fokus auf das erste Element, auf das [test] zutrifft. Liefert
  /// `false`, wenn es keines gibt, etwa weil die Zeile noch nicht aufgebaut ist.
  bool enterWhere(bool Function(FocusNode node) test) {
    for (final node in _targets) {
      if (test(node)) {
        node.requestFocus();
        return true;
      }
    }
    return false;
  }

  void dispose() => _group.dispose();
}

/// Spalte, die der Fokus nur über links und rechts verlässt, nach oben und
/// unten nur, wo [up] oder [down] ein Ziel nennen.
///
/// Der Flutter-Standard sucht das nächste Element auf dem ganzen Bildschirm und
/// landet am Listenende oder bei schnellem Blättern in der Nachbarspalte.
class FocusColumn extends StatefulWidget {
  const FocusColumn({
    super.key,
    required this.controller,
    required this.child,
    this.left,
    this.right,
    this.up,
    this.down,
  });

  final FocusColumnController controller;
  final FocusColumnController? left;
  final FocusColumnController? right;

  /// Ziel über der obersten Zeile, etwa die Kopfleiste.
  final FocusColumnController? up;

  /// Ziel unter der untersten Zeile. Gefragt wird erst beim Drücken.
  final FocusColumnController? Function()? down;
  final Widget child;

  @override
  State<FocusColumn> createState() => _FocusColumnState();
}

class _FocusColumnState extends State<FocusColumn> {
  FocusColumnController get _controller => widget.controller;

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      DirectionalFocusIntent: CallbackAction<DirectionalFocusIntent>(
        onInvoke: (intent) {
          _move(intent.direction);
          return null;
        },
      ),
    },
    child: Focus(
      focusNode: _controller._group,
      skipTraversal: true,
      canRequestFocus: false,
      child: widget.child,
    ),
  );

  void _move(TraversalDirection direction) {
    final current = FocusManager.instance.primaryFocus;
    if (current == null) return;
    _controller._last = current;
    final next = _nearest(current, direction);
    if (next != null) {
      next.requestFocus();
      return;
    }
    switch (direction) {
      case TraversalDirection.left:
        widget.left?.enter();
      case TraversalDirection.right:
        widget.right?.enter();
      case TraversalDirection.up:
        widget.up?.enter();
      case TraversalDirection.down:
        widget.down?.call()?.enter();
    }
  }

  FocusNode? _nearest(FocusNode current, TraversalDirection direction) {
    final from = current.rect;
    final vertical =
        direction == TraversalDirection.up ||
        direction == TraversalDirection.down;
    final forward =
        direction == TraversalDirection.down ||
        direction == TraversalDirection.right;

    FocusNode? best;
    var bestDistance = double.infinity;
    for (final node in _controller._targets) {
      if (node == current) continue;
      final offset = node.rect.center - from.center;
      final along = (vertical ? offset.dy : offset.dx) * (forward ? 1 : -1);
      final across = (vertical ? offset.dx : offset.dy).abs();
      // Elemente derselben Zeile liegen nicht darüber oder darunter, Elemente
      // anderer Zeilen nicht daneben.
      final inDirection = vertical
          ? along > from.height / 2
          : along > 1 && across < (from.height + node.rect.height) / 2 - 1;
      if (!inDirection) continue;
      // In Laufrichtung zählt die Entfernung, seitlich nur bei Gleichstand.
      final distance = along * 1000 + across;
      if (distance < bestDistance) {
        bestDistance = distance;
        best = node;
      }
    }
    return best;
  }
}
