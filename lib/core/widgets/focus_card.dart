import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import 'glass.dart';
import 'highlight.dart';

/// Grundbaustein für alles Anwählbare. Fokus per Fernbedienung oder Tastatur
/// zeigt einen Rahmen und vergrößert leicht, Maus und Touch funktionieren auch.
class FocusCard extends StatefulWidget {
  const FocusCard({
    super.key,
    required this.child,
    required this.onTap,
    this.autofocus = false,
    this.focusNode,
    this.borderRadius = AppTheme.radius,
    this.focusedScale = 1.04,
    this.color = AppColors.glass,
    this.outline,
    this.fillOnFocus = true,
    this.gradient,
    this.semanticLabel,
    this.onHighlight,
    this.onFocusChanged,
  });

  final Widget child;

  /// `null` deaktiviert die Karte, sie ist dann nicht anwählbar.
  final VoidCallback? onTap;
  final bool autofocus;
  final FocusNode? focusNode;
  final BorderRadius borderRadius;
  final double focusedScale;
  final Color color;
  final Gradient? gradient;

  /// Angewählt wird die Fläche mit dem Verlauf gefüllt, sonst nur umrandet.
  final bool fillOnFocus;

  /// Kante im Ruhezustand. Ohne Angabe eine unauffällige, bei durchsichtigen
  /// Karten gar keine.
  final Gradient? outline;
  final String? semanticLabel;

  /// Meldet, wenn die Karte angewählt oder mit der Maus überfahren wird.
  final VoidCallback? onHighlight;

  /// Meldet, wenn die Karte den Fokus bekommt oder verliert.
  final ValueChanged<bool>? onFocusChanged;

  @override
  State<FocusCard> createState() => _FocusCardState();
}

class _FocusCardState extends State<FocusCard> {
  static const _duration = Duration(milliseconds: 140);
  static const _whiteOutline = LinearGradient(
    colors: [Colors.white, Colors.white],
  );

  /// Zeitpunkt des letzten Fokuswechsels, gemeinsam für alle Karten.
  static DateTime _lastFocusChange = DateTime(0);

  bool _focused = false;
  bool _hovered = false;

  /// Eigener Fokusknoten, damit ein Tippen oder Klicken die Karte fokussiert.
  /// Nur so merkt sich der Screen darunter die Stelle und findet sie nach dem
  /// Zurückkommen wieder, statt den Fokus auf das erste Element zu setzen.
  FocusNode? _ownNode;
  FocusNode get _node => widget.focusNode ?? (_ownNode ??= FocusNode());

  @override
  void dispose() {
    _ownNode?.dispose();
    super.dispose();
  }

  void _tapped() {
    final onTap = widget.onTap;
    if (onTap == null) return;
    if (!_node.hasFocus) _node.requestFocus();
    onTap();
  }

  /// Liegt die Karte ganz im sichtbaren Bereich ihrer Liste?
  bool _fullyVisible() {
    final viewport = Scrollable.maybeOf(context)?.context.findRenderObject();
    final box = context.findRenderObject();
    if (viewport is! RenderBox || box is! RenderBox || !box.attached) {
      return false;
    }
    final rect = box.localToGlobal(Offset.zero, ancestor: viewport) & box.size;
    final visible = Offset.zero & viewport.size;
    if (visible.contains(rect.topLeft) && visible.contains(rect.bottomRight)) {
      return true;
    }
    // Mit Maus oder Finger genügt es, wenn die Mitte zu sehen ist.
    return FocusManager.instance.highlightMode == FocusHighlightMode.touch &&
        visible.contains(rect.center);
  }

  void _onFocusChange(bool focused) {
    widget.onFocusChanged?.call(focused);
    if (!focused) return;
    widget.onHighlight?.call();
    // Eine Karte, die schon ganz zu sehen ist, bleibt wo sie ist. So springt
    // die Liste nicht, wenn der Fokus nach dem Schließen eines Screens
    // zurückkehrt oder man mit der Maus klickt.
    if (_fullyVisible()) return;
    // Bei gedrückt gehaltener Taste ohne Animation: Sonst käme die Liste nicht
    // hinterher und der Fokus spränge aus ihr heraus.
    final now = DateTime.now();
    final fast = now.difference(_lastFocusChange) < _duration;
    _lastFocusChange = now;
    Scrollable.ensureVisible(
      context,
      alignment: 0.5,
      duration: fast ? Duration.zero : _duration,
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    // Auf farbigen Flächen ginge ein bunter Rahmen unter.
    final hasFill = widget.gradient != null;
    final outline = _focused
        ? (hasFill ? _whiteOutline : AppGradients.brand)
        : widget.outline ??
              (hasFill || widget.color == Colors.transparent
                  ? null
                  : AppGradients.outline);
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticLabel,
      child: FocusableActionDetector(
        enabled: enabled,
        autofocus: widget.autofocus,
        focusNode: _node,
        mouseCursor: enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onFocusChange: _onFocusChange,
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        onShowHoverHighlight: (value) {
          setState(() => _hovered = value);
          if (value) widget.onHighlight?.call();
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => widget.onTap?.call(),
          ),
        },
        child: GestureDetector(
          onTap: _tapped,
          child: AnimatedScale(
            scale: _focused ? widget.focusedScale : 1,
            duration: _duration,
            curve: Curves.easeOut,
            child: CustomPaint(
              foregroundPainter: outline == null
                  ? null
                  : OutlinePainter(
                      gradient: outline,
                      borderRadius: widget.borderRadius,
                      width: _focused ? 3 : 1,
                    ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: hasFill || (_focused && widget.fillOnFocus)
                      ? null
                      : widget.color,
                  gradient:
                      widget.gradient ??
                      (_focused && widget.fillOnFocus
                          ? AppGradients.selected
                          : null),
                  borderRadius: widget.borderRadius,
                  boxShadow: [
                    if (_focused)
                      BoxShadow(
                        color: AppColors.violet.withValues(alpha: 0.45),
                        blurRadius: 24,
                      ),
                  ],
                ),
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    borderRadius: widget.borderRadius,
                    color: _hovered && !_focused
                        ? Colors.white.withValues(alpha: 0.06)
                        : null,
                  ),
                  // Platz für den Rahmen, damit er den Inhalt nicht verdeckt.
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Opacity(
                      opacity: enabled ? 1 : 0.5,
                      // Lange Texte laufen, solange die Karte markiert ist.
                      child: Highlight(
                        active: _focused || _hovered,
                        child: widget.child,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
